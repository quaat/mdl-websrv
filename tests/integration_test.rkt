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
  (define out-tail (port->string out))
  (define err-txt (port->string err))
  (close-input-port out)
  (close-input-port err)
  (check-equal? status 0 (format "expected exit 0 on SIGINT, got ~a (stderr: ~a)" status err-txt))
  (check-regexp-match #rx"Shutting down MDL HTTP server" out-tail))

(define (raw-http-exchange host port payload-bytes)
  (define-values (in out) (tcp-connect host port))
  (write-bytes payload-bytes out)
  (flush-output out)
  (define resp (port->bytes in))
  (close-input-port in)
  (close-output-port out)
  resp)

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

(test-case "Integration: ephemeral port covers all HTTP cases, robustness, and clean shutdown"
  (define-values (proc out err) (start-server-process #:port 0))
  (define bound-port #f)
  (dynamic-wind
    void
    (lambda ()
      (define-values (host p) (wait-for-readiness proc out err))
      (set! bound-port p)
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

      ;; 2. HTTP/1.0 GET /
      (define r10 (raw-http-exchange host p #"GET / HTTP/1.0\r\n\r\n"))
      (define-values (h10 b10) (split-http-response r10))
      (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h10)
      (check-equal? b10 #"hello from MDL")

      ;; 3. GET /unknown -> 404 Not Found
      (define r404 (raw-http-exchange host p #"GET /unknown HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h404 _b404) (split-http-response r404))
      (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" h404)

      ;; 4. POST / -> 405 Method Not Allowed with Allow: GET
      (define r405 (raw-http-exchange host p #"POST / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h405 _b405) (split-http-response r405))
      (check-regexp-match #rx"^HTTP/1\\.1 405 Method Not Allowed\r\n" h405)
      (check-regexp-match #rx"\r\nAllow: GET\r\n" h405)

      ;; 5. Malformed request (text and invalid UTF-8 bytes) -> 400 Bad Request
      (define r400a (raw-http-exchange host p #"BAD REQUEST\r\n\r\n"))
      (define-values (h400a _b400a) (split-http-response r400a))
      (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n" h400a)

      (define r400b (raw-http-exchange host p #"\xff\xfe / HTTP/1.1\r\n\r\n"))
      (define-values (h400b _b400b) (split-http-response r400b))
      (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n" h400b)

      ;; 6. Oversized request (> 8192 bytes without CRLFCRLF) -> 400 Bad Request, server stays up
      (define big (bytes-append (make-bytes 9000 (char->integer #\A)) #"\r\n\r\n"))
      (define rbig (raw-http-exchange host p big))
      (define-values (hbig _bbig) (split-http-response rbig))
      (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n" hbig)

      ;; 7. Unexpected client disconnect (immediate close with 0 bytes)
      (let-values ([(in0 out0) (tcp-connect host p)])
        (close-output-port out0)
        (close-input-port in0))

      ;; 8. Partial request then abrupt EOF -> 400 or clean close, server stays up
      (let-values ([(in1 out1) (tcp-connect host p)])
        (write-bytes #"GET /" out1)
        (flush-output out1)
        (close-output-port out1)
        (define resp-part (port->bytes in1))
        (close-input-port in1)
        (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n"
                            (bytes->string/latin-1 resp-part)))

      ;; 9. Incomplete request that hangs until server read timeout (2000ms) -> recovers
      (let-values ([(in2 out2) (tcp-connect host p)])
        (write-bytes #"GET /" out2)
        (flush-output out2)
        (define resp-timeout (port->bytes in2))
        (close-input-port in2)
        (close-output-port out2)
        (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n"
                            (bytes->string/latin-1 resp-timeout)))

      ;; 9b. Silent client connects, sends 0 bytes, and waits past read timeout -> clean close
      (let-values ([(in3 out3) (tcp-connect host p)])
        (define resp-silent (port->bytes in3))
        (close-input-port in3)
        (close-output-port out3)
        (check-equal? resp-silent #""))

      ;; 10. Multiple successive GET / requests without restart
      (for ([_ (in-range 5)])
        (define r (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
        (define-values (_h b) (split-http-response r))
        (check-equal? b #"hello from MDL"))

      ;; 11. Graceful SIGINT shutdown and port release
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
      (define out-txt (port->string out))
      (define err-txt (port->string err))
      (close-input-port out)
      (close-input-port err)
      (check-not-equal? status 0)
      (check-regexp-match #rx"Failed to bind" (string-append out-txt err-txt)))
    (lambda ()
      (tcp-close blocker))))

(test-case "Integration: default port 9890 serves exact 'hello from MDL' to curl and releases port"
  (ensure-port-free! "127.0.0.1" 9890)
  (define-values (proc out err) (start-server-process))
  (dynamic-wind
    void
    (lambda ()
      (define-values (host p) (wait-for-readiness proc out err))
      (check-equal? host "127.0.0.1")
      (check-equal? p 9890)

      ;; Verify real curl command from FR-02 twice
      (check-not-false curl-exe "curl executable not found in PATH")
      (for ([_ (in-range 2)])
        (define buf (open-output-bytes))
        (define ok?
          (parameterize ([current-output-port buf])
            (system* curl-exe "--fail" "--silent" "--show-error" "http://localhost:9890/")))
        (check-true ok? "curl --fail http://localhost:9890/ failed")
        (check-equal? (get-output-bytes buf) #"hello from MDL"))

      ;; Verify raw HTTP headers on 9890
      (define raw (raw-http-exchange "127.0.0.1" 9890 #"GET / HTTP/1.1\r\nHost: localhost:9890\r\n\r\n"))
      (define-values (hdrs body) (split-http-response raw))
      (check-equal?
       hdrs
       (string-append
        "HTTP/1.1 200 OK\r\n"
        "Content-Type: text/plain; charset=utf-8\r\n"
        "Content-Length: 14\r\n"
        "Connection: close"))
      (check-equal? body #"hello from MDL")

      (stop-server-gracefully proc out err)
      (define relisten (tcp-listen 9890 4 #t "127.0.0.1"))
      (tcp-close relisten))
    (lambda ()
      (when (eq? (subprocess-status proc) 'running)
        (subprocess-kill proc #t)
        (subprocess-wait proc))
      (unless (port-closed? out) (close-input-port out))
      (unless (port-closed? err) (close-input-port err)))))
