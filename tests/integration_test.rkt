#lang racket/base

(require rackunit
         racket/tcp
         racket/port
         racket/path
         racket/string
         racket/system
         racket/runtime-path)

(define-runtime-path main-rkt-path "../src/main.rkt")
(define racket-exe (find-executable-path "racket"))
(define curl-exe (find-executable-path "curl"))

(define (read-line-timeout port timeout-sec)
  (define ready (sync/timeout timeout-sec port))
  (and ready (read-line port 'any)))

(define (read-all-bytes-bounded in [timeout-sec 8])
  (define deadline (+ (current-inexact-monotonic-milliseconds) (* timeout-sec 1000)))
  (define buf (make-bytes 4096))
  (define out (open-output-bytes))
  (let loop ()
    (define rem-sec (/ (- deadline (current-inexact-monotonic-milliseconds)) 1000.0))
    (when (<= rem-sec 0)
      (fail (format "bounded socket read exceeded ~a s" timeout-sec)))
    (unless (sync/timeout rem-sec in)
      (fail (format "socket read timed out after ~a s" timeout-sec)))
    (define n (read-bytes-avail! buf in))
    (cond
      [(eof-object? n) (get-output-bytes out)]
      [else
       (write-bytes buf out 0 n)
       (loop)])))

(define (start-server-process #:port [port #f] #:host [host "127.0.0.1"])
  (define args
    (append (list (path->string main-rkt-path) "--host" host)
            (if port (list "--port" (number->string port)) '())))
  (define-values (proc out in err)
    (apply subprocess #f #f #f racket-exe args))
  (close-output-port in)
  (values proc out err))

(define (wait-for-readiness proc out err [timeout-sec 10])
  (define line (read-line-timeout out timeout-sec))
  (unless (string? line)
    (define err-txt (if (sync/timeout 0.1 err) (port->string err) ""))
    (subprocess-kill proc #t)
    (subprocess-wait proc)
    (error 'wait-for-readiness "server failed to emit readiness line (stderr: ~a)" err-txt))
  (define m (regexp-match #px"^MDL HTTP server listening on http://([^:]+):([0-9]+)$" line))
  (unless m
    (subprocess-kill proc #t)
    (subprocess-wait proc)
    (error 'wait-for-readiness "unexpected readiness line: ~s" line))
  (values (cadr m) (string->number (caddr m))))

(define (stop-server-gracefully proc out err)
  (subprocess-kill proc #f)
  (define done (sync/timeout 5 proc))
  (unless done
    (subprocess-kill proc #t)
    (subprocess-wait proc)
    (fail "server did not exit promptly on SIGINT"))
  (define status (subprocess-status proc))
  (define out-tail (if (sync/timeout 1 out) (port->string out) ""))
  (define err-txt (if (sync/timeout 1 err) (port->string err) ""))
  (close-input-port out)
  (close-input-port err)
  (check-equal? status 0 (format "expected exit 0 on SIGINT, got ~a (stderr: ~a)" status err-txt))
  (check-regexp-match #rx"Shutting down MDL HTTP server" out-tail))

(define (raw-http-exchange host port payload-bytes [timeout-sec 8])
  (define-values (in out) (tcp-connect host port))
  (dynamic-wind
    void
    (lambda ()
      (write-bytes payload-bytes out)
      (flush-output out)
      (read-all-bytes-bounded in timeout-sec))
    (lambda ()
      (with-handlers ([exn:fail? void]) (close-input-port in))
      (with-handlers ([exn:fail? void]) (close-output-port out)))))

(define (split-http-response resp-bytes)
  (define m (regexp-match #rx#"^(.*?)\r\n\r\n(.*)$" resp-bytes))
  (unless m
    (fail (format "response missing CRLFCRLF separator: ~s" resp-bytes)))
  (values (bytes->string/utf-8 (cadr m)) (caddr m)))

(define (ensure-port-free! host port)
  (define occupied?
    (with-handlers ([exn:fail:network? (lambda (_) #f)])
      (define-values (in out) (tcp-connect host port))
      (close-input-port in)
      (close-output-port out)
      #t))
  (when occupied?
    (fail (format "Target port ~a:~a is already occupied by an unrelated process" host port))))

(test-case "Integration H1: HTTP/1.0 & 1.1, HEAD, Host/framing validation, 8192 boundaries, and deadlines"
  (define-values (proc out err) (start-server-process #:port 0))
  (dynamic-wind
    void
    (lambda ()
      (define-values (host p) (wait-for-readiness proc out err))
      (check-equal? host "127.0.0.1")
      (check-true (> p 0))

      ;; 1. HTTP/1.1 GET /
      (define r1 (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h1 b1) (split-http-response r1))
      (check-equal?
       h1
       (string-append
        "HTTP/1.1 200 OK\r\n"
        "Content-Type: text/plain; charset=utf-8\r\n"
        "Content-Length: 14\r\n"
        "Connection: close"))
      (check-equal? b1 #"hello from MDL")

      ;; 2. HTTP/1.1 HEAD / preserves Content-Length: 14 and emits empty body
      (define rhead (raw-http-exchange host p #"HEAD / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (hhead bhead) (split-http-response rhead))
      (check-equal? hhead h1)
      (check-equal? bhead #"")

      ;; 3. HTTP/1.0 GET / without Host
      (define r10 (raw-http-exchange host p #"GET / HTTP/1.0\r\n\r\n"))
      (define-values (h10 b10) (split-http-response r10))
      (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h10)
      (check-equal? b10 #"hello from MDL")

      ;; 4. Query component split: /?v=2 routes to /
      (define rq (raw-http-exchange host p #"GET /?v=2 HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (_hq bq) (split-http-response rq))
      (check-equal? bq #"hello from MDL")

      ;; 5. GET /unknown -> 404 Not Found; HEAD /unknown -> 404 empty body
      (define r404 (raw-http-exchange host p #"GET /unknown HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h404 b404) (split-http-response r404))
      (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" h404)
      (check-true (> (bytes-length b404) 0))

      (define r404h (raw-http-exchange host p #"HEAD /unknown HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h404h b404h) (split-http-response r404h))
      (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" h404h)
      (check-equal? b404h #"")

      ;; 6. POST / -> 405 Method Not Allowed with Allow: GET, HEAD
      (define r405 (raw-http-exchange host p #"POST / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h405 _b405) (split-http-response r405))
      (check-regexp-match #rx"^HTTP/1\\.1 405 Method Not Allowed\r\n" h405)
      (check-regexp-match #rx"\r\nAllow: GET, HEAD\r\n" h405)

      ;; 7. Missing Host in HTTP/1.1, duplicate Host, obs-fold, framing rejections
      (for ([req (in-list
                  (list #"BAD REQUEST\r\n\r\n"
                        #"\xff\xfe / HTTP/1.1\r\nHost: localhost\r\n\r\n"
                        #"GET / HTTP/1.1\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: localhost\r\n folded: x\r\n\r\n"))])
        (define r (raw-http-exchange host p req))
        (define-values (hdr _b) (split-http-response r))
        (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n" hdr))

      (define rte (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n"))
      (define-values (hte _bte) (split-http-response rte))
      (check-regexp-match #rx"^HTTP/1\\.1 501 Not Implemented\r\n" hte)

      (define rcl (raw-http-exchange host p #"POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 4\r\n\r\nbody"))
      (define-values (hcl _bcl) (split-http-response rcl))
      (check-regexp-match #rx"^HTTP/1\\.1 413 Content Too Large\r\n" hcl)

      ;; 8. Header-size boundaries: 8191, 8192, 8193, split CRLFCRLF, and extra bytes after header
      (define prefix "GET / HTTP/1.1\r\nHost: localhost\r\nX-Pad: ")
      (define suffix "\r\n\r\n")
      (define fixed (+ (string-length prefix) (string-length suffix)))

      (for ([sz (in-list '(8191 8192))])
        (define req (string->bytes/utf-8 (string-append prefix (make-string (- sz fixed) #\a) suffix)))
        (check-equal? (bytes-length req) sz)
        (define r (raw-http-exchange host p req))
        (define-values (h b) (split-http-response r))
        (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h)
        (check-equal? b #"hello from MDL"))

      (define req-8193 (string->bytes/utf-8 (string-append prefix (make-string (- 8193 fixed) #\a) suffix)))
      (check-equal? (bytes-length req-8193) 8193)
      (define r-8193 (raw-http-exchange host p req-8193))
      (define-values (h-8193 _b8193) (split-http-response r-8193))
      (check-regexp-match #rx"^HTTP/1\\.1 431 Request Header Fields Too Large\r\n" h-8193)

      ;; Additional bytes following a complete 8192-byte header
      (define req-8192-extra
        (bytes-append (string->bytes/utf-8 (string-append prefix (make-string (- 8192 fixed) #\a) suffix))
                      #"EXTRA-TRAILING-BYTES"))
      (define r-extra (raw-http-exchange host p req-8192-extra))
      (define-values (h-extra b-extra) (split-http-response r-extra))
      (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h-extra)
      (check-equal? b-extra #"hello from MDL")

      ;; Header terminator split across TCP chunks
      (let-values ([(in-s out-s) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda ()
            (write-bytes #"GET / HTTP/1.1\r\nHo" out-s)
            (flush-output out-s)
            (sleep 0.05)
            (write-bytes #"st: localhost\r\n\r" out-s)
            (flush-output out-s)
            (sleep 0.05)
            (write-bytes #"\n" out-s)
            (flush-output out-s)
            (define resp (read-all-bytes-bounded in-s 5))
            (define-values (hs bs) (split-http-response resp))
            (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" hs)
            (check-equal? bs #"hello from MDL"))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in-s))
            (with-handlers ([exn:fail? void]) (close-output-port out-s)))))

      ;; 9. Unexpected client disconnect (immediate close with 0 bytes)
      (let-values ([(in0 out0) (tcp-connect host p)])
        (close-output-port out0)
        (close-input-port in0))

      ;; 10. Partial request then abrupt EOF -> 400 Bad Request
      (let-values ([(in1 out1) (tcp-connect host p)])
        (write-bytes #"GET /" out1)
        (flush-output out1)
        (close-output-port out1)
        (define resp-part (read-all-bytes-bounded in1 5))
        (close-input-port in1)
        (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n"
                            (bytes->string/latin-1 resp-part)))

      ;; 11. Partial request idle timeout (> 2000ms) -> 408 Request Timeout
      (let-values ([(in2 out2) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda ()
            (write-bytes #"GET /" out2)
            (flush-output out2)
            (define resp-timeout (read-all-bytes-bounded in2 6))
            (check-regexp-match #rx"^HTTP/1\\.1 408 Request Timeout\r\n"
                                (bytes->string/latin-1 resp-timeout)))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in2))
            (with-handlers ([exn:fail? void]) (close-output-port out2)))))

      ;; 12. Silent client connects, sends 0 bytes, and waits past read timeout -> clean close
      (let-values ([(in3 out3) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda ()
            (define resp-silent (read-all-bytes-bounded in3 6))
            (check-equal? resp-silent #""))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in3))
            (with-handlers ([exn:fail? void]) (close-output-port out3)))))

      ;; 13. F02: Slow-trickle chunks every 800ms crossing 5000ms absolute deadline -> 408 Request Timeout
      (let-values ([(in4 out4) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda ()
            (define start-ms (current-inexact-monotonic-milliseconds))
            (write-bytes #"GET / HTTP/1.1\r\nHost: " out4)
            (flush-output out4)
            (let trickle ()
              (when (and (< (- (current-inexact-monotonic-milliseconds) start-ms) 6500)
                         (not (sync/timeout 0.8 in4)))
                (with-handlers ([exn:fail? void])
                  (write-bytes #"a" out4)
                  (flush-output out4)
                  (trickle))))
            (define resp-trickle (read-all-bytes-bounded in4 5))
            (define elapsed (- (current-inexact-monotonic-milliseconds) start-ms))
            (check-regexp-match #rx"^HTTP/1\\.1 408 Request Timeout\r\n"
                                (bytes->string/latin-1 resp-trickle))
            (check-true (< elapsed 7500) (format "absolute deadline took ~a ms" elapsed)))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in4))
            (with-handlers ([exn:fail? void]) (close-output-port out4)))))

      ;; 14. Multiple successive GET / requests without restart (after all error conditions)
      (for ([_ (in-range 5)])
        (define r (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
        (define-values (_h b) (split-http-response r))
        (check-equal? b #"hello from MDL"))

      ;; 15. Graceful SIGINT shutdown and port release
      (stop-server-gracefully proc out err)
      (define relisten (tcp-listen p 4 #t "127.0.0.1"))
      (tcp-close relisten))
    (lambda ()
      (when (eq? (subprocess-status proc) 'running)
        (subprocess-kill proc #t)
        (subprocess-wait proc))
      (unless (port-closed? out) (close-input-port out))
      (unless (port-closed? err) (close-input-port err)))))

(test-case "Integration: occupied port causes clear non-zero startup failure"
  (define blocker (tcp-listen 0 4 #t "127.0.0.1"))
  (define-values (_h occupied-port __ ___) (tcp-addresses blocker #t))
  (dynamic-wind
    void
    (lambda ()
      (define-values (proc out err) (start-server-process #:port occupied-port))
      (define done (sync/timeout 10 proc))
      (check-not-false done "server should exit promptly on occupied port")
      (define status (subprocess-status proc))
      (define out-txt (if (sync/timeout 1 out) (port->string out) ""))
      (define err-txt (if (sync/timeout 1 err) (port->string err) ""))
      (close-input-port out)
      (close-input-port err)
      (check-not-equal? status 0)
      (check-regexp-match #rx"Failed to bind" (string-append out-txt err-txt)))
    (lambda ()
      (tcp-close blocker))))

(test-case "Integration: default port 9890 serves bounded curl requests and releases port"
  (ensure-port-free! "127.0.0.1" 9890)
  (define-values (proc out err) (start-server-process))
  (dynamic-wind
    void
    (lambda ()
      (define-values (host p) (wait-for-readiness proc out err))
      (check-equal? host "127.0.0.1")
      (check-equal? p 9890)

      (check-not-false curl-exe "curl executable not found in PATH")
      (for ([_ (in-range 2)])
        (define buf (open-output-bytes))
        (define ok?
          (parameterize ([current-output-port buf])
            (system* curl-exe "--max-time" "5" "--fail" "--silent" "--show-error"
                     "http://localhost:9890/")))
        (check-true ok? "curl --fail http://localhost:9890/ failed")
        (check-equal? (get-output-bytes buf) #"hello from MDL"))

      (stop-server-gracefully proc out err)
      (define relisten (tcp-listen 9890 4 #t "127.0.0.1"))
      (tcp-close relisten))
    (lambda ()
      (when (eq? (subprocess-status proc) 'running)
        (subprocess-kill proc #t)
        (subprocess-wait proc))
      (unless (port-closed? out) (close-input-port out))
      (unless (port-closed? err) (close-input-port err)))))
