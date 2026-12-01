#lang racket/base

(require rackunit
         racket/tcp
         racket/port
         racket/path
         racket/file
         racket/string
         racket/system
         racket/runtime-path
         mdl/runtime/core
         "../src/tcp_bridge.rkt"
         "../src/host_ext.rkt")

(define-runtime-path main-rkt-path "../src/main.rkt")
(define-runtime-path http-mdl-path "../src/http.mdl")
(define-runtime-path app-mdl-path "../src/app.mdl")
(define-runtime-path server-mdl-path "../src/server.mdl")
(define-runtime-path www-dir-path "../www")
(define racket-exe (find-executable-path "racket"))
(define curl-exe (find-executable-path "curl"))

(define (make-tmp-dir [prefix "mdl-websrv-it-~a"])
  (define base (or (getenv "TMPDIR") "/tmp"))
  (make-temporary-directory prefix #:base-dir base))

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

(define (start-server-process #:port [port #f] #:host [host "127.0.0.1"] #:doc-root [doc-root #f])
  (define args
    (append (list (path->string main-rkt-path) "--host" host)
            (if port (list "--port" (number->string port)) '())
            (if doc-root (list "--doc-root" (path->string doc-root)) '())))
  (define-values (proc out in err)
    (apply subprocess #f #f #f racket-exe args))
  (close-output-port in)
  (values proc out err))

(define (read-available-bounded port [timeout-sec 0.5])
  (define out (open-output-bytes))
  (define buf (make-bytes 4096))
  (let loop ()
    (when (sync/timeout timeout-sec port)
      (define n (read-bytes-avail!* buf port))
      (when (and (exact-positive-integer? n) (> n 0))
        (write-bytes buf out 0 n)
        (loop))))
  (bytes->string/utf-8 (get-output-bytes out)))

(define (wait-for-readiness proc out err [timeout-sec 10])
  (define line (read-line-timeout out timeout-sec))
  (unless (string? line)
    (subprocess-kill proc #t)
    (sync/timeout 2 proc)
    (define err-txt (read-available-bounded err 0.2))
    (error 'wait-for-readiness "server failed to emit readiness line (stderr: ~a)" err-txt))
  (define m (regexp-match #px"^MDL HTTP server listening on http://([^:]+):([0-9]+)$" line))
  (unless m
    (subprocess-kill proc #t)
    (sync/timeout 2 proc)
    (error 'wait-for-readiness "unexpected readiness line: ~s" line))
  (values (cadr m) (string->number (caddr m))))

(define (stop-server-gracefully proc out err)
  (subprocess-kill proc #f)
  (define done (sync/timeout 5 proc))
  (unless done
    (subprocess-kill proc #t)
    (sync/timeout 2 proc)
    (fail "server did not exit promptly on SIGINT"))
  (define status (subprocess-status proc))
  (define out-tail (read-available-bounded out 0.5))
  (define err-txt (read-available-bounded err 0.2))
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

(test-case "Integration A/E: HTTP/1.0 & 1.1, HEAD, Host/framing, 8192 bounds, deadlines, backpressure"
  (define-values (proc out err) (start-server-process #:port 0))
  (define expected-index (file->bytes (build-path www-dir-path "index.html")))
  (define expected-about (file->bytes (build-path www-dir-path "about.html")))
  (dynamic-wind
    void
    (lambda ()
      (define-values (host p) (wait-for-readiness proc out err))
      (check-equal? host "127.0.0.1")
      (check-true (> p 0))

      ;; 1. HTTP/1.1 GET / and /index.html and /about.html match disk bytes exactly
      (for ([path (in-list '("/" "/index.html" "/index.html?v=2"))])
        (define req (string->bytes/utf-8 (format "GET ~a HTTP/1.1\r\nHost: localhost\r\n\r\n" path)))
        (define r (raw-http-exchange host p req))
        (define-values (h b) (split-http-response r))
        (check-equal?
         h
         (format (string-append
                  "HTTP/1.1 200 OK\r\n"
                  "Content-Type: text/html; charset=utf-8\r\n"
                  "Content-Length: ~a\r\n"
                  "Cache-Control: no-store\r\n"
                  "Connection: close")
                 (bytes-length expected-index)))
        (check-equal? b expected-index))

      (define r-about (raw-http-exchange host p #"GET /about.html HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h-about b-about) (split-http-response r-about))
      (check-regexp-match (regexp (format "Content-Length: ~a\r\n" (bytes-length expected-about))) h-about)
      (check-equal? b-about expected-about)

      ;; 2. HEAD / preserves exact GET Content-Length and emits empty body
      (define rhead (raw-http-exchange host p #"HEAD / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (hhead bhead) (split-http-response rhead))
      (check-regexp-match (regexp (format "Content-Length: ~a\r\n" (bytes-length expected-index))) hhead)
      (check-equal? bhead #"")

      ;; 3. HTTP/1.0 GET / without Host
      (define r10 (raw-http-exchange host p #"GET / HTTP/1.0\r\n\r\n"))
      (define-values (h10 b10) (split-http-response r10))
      (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h10)
      (check-equal? b10 expected-index)

      ;; 4. GET /unknown -> 404; HEAD /unknown -> 404 empty body
      (define r404 (raw-http-exchange host p #"GET /unknown HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h404 b404) (split-http-response r404))
      (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" h404)
      (check-true (> (bytes-length b404) 0))

      (define r404h (raw-http-exchange host p #"HEAD /unknown HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h404h b404h) (split-http-response r404h))
      (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" h404h)
      (check-equal? b404h #"")

      ;; 5. POST / -> 405 Method Not Allowed with Allow: GET, HEAD
      (define r405 (raw-http-exchange host p #"POST / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
      (define-values (h405 _b405) (split-http-response r405))
      (check-regexp-match #rx"^HTTP/1\\.1 405 Method Not Allowed\r\n" h405)
      (check-regexp-match #rx"\r\nAllow: GET, HEAD\r\n" h405)

      ;; 6. Malformed, missing/duplicate/invalid Host, invalid header name, obs-fold, framing rejections
      (for ([req (in-list
                  (list #"BAD REQUEST\r\n\r\n"
                        #"\xff\xfe / HTTP/1.1\r\nHost: localhost\r\n\r\n"
                        #"GET / HTTP/1.1\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: bad host\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: localhost\r\nBad(Name): x\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: localhost\r\n folded: x\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: localhost\r\nContent-Length: abc\r\n\r\n"
                        #"GET / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\nContent-Length: 0\r\n\r\n"))])
        (define r (raw-http-exchange host p req))
        (define-values (hdr _b) (split-http-response r))
        (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n" hdr))

      (define rte (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n"))
      (define-values (hte _bte) (split-http-response rte))
      (check-regexp-match #rx"^HTTP/1\\.1 501 Not Implemented\r\n" hte)

      (define rcl (raw-http-exchange host p #"POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 4\r\n\r\nbody"))
      (define-values (hcl _bcl) (split-http-response rcl))
      (check-regexp-match #rx"^HTTP/1\\.1 413 Content Too Large\r\n" hcl)

      ;; 7. Header-size boundaries: 8191, 8192, 8193, split CRLFCRLF, extra bytes
      (define prefix "GET / HTTP/1.1\r\nHost: localhost\r\nX-Pad: ")
      (define suffix "\r\n\r\n")
      (define fixed (+ (string-length prefix) (string-length suffix)))

      (for ([sz (in-list '(8191 8192))])
        (define req (string->bytes/utf-8 (string-append prefix (make-string (- sz fixed) #\a) suffix)))
        (check-equal? (bytes-length req) sz)
        (define r (raw-http-exchange host p req))
        (define-values (h b) (split-http-response r))
        (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h)
        (check-equal? b expected-index))

      (define req-8193 (string->bytes/utf-8 (string-append prefix (make-string (- 8193 fixed) #\a) suffix)))
      (check-equal? (bytes-length req-8193) 8193)
      (define r-8193 (raw-http-exchange host p req-8193))
      (define-values (h-8193 _b8193) (split-http-response r-8193))
      (check-regexp-match #rx"^HTTP/1\\.1 431 Request Header Fields Too Large\r\n" h-8193)

      (define req-8192-extra
        (bytes-append (string->bytes/utf-8 (string-append prefix (make-string (- 8192 fixed) #\a) suffix))
                      #"EXTRA-TRAILING-BYTES"))
      (define r-extra (raw-http-exchange host p req-8192-extra))
      (define-values (h-extra b-extra) (split-http-response r-extra))
      (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h-extra)
      (check-equal? b-extra expected-index)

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
            (check-equal? bs expected-index))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in-s))
            (with-handlers ([exn:fail? void]) (close-output-port out-s)))))

      ;; 8. Network reliability: abrupt EOF, partial EOF, partial timeout, silent timeout, slow trickle
      (let-values ([(in0 out0) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda () (void))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-output-port out0))
            (with-handlers ([exn:fail? void]) (close-input-port in0)))))

      (let-values ([(in1 out1) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda ()
            (write-bytes #"GET /" out1)
            (flush-output out1)
            (close-output-port out1)
            (define resp-part (read-all-bytes-bounded in1 5))
            (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n"
                                (bytes->string/latin-1 resp-part)))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-output-port out1))
            (with-handlers ([exn:fail? void]) (close-input-port in1)))))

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

      (let-values ([(in3 out3) (tcp-connect host p)])
        (dynamic-wind
          void
          (lambda ()
            (define resp-silent (read-all-bytes-bounded in3 6))
            (check-equal? resp-silent #""))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in3))
            (with-handlers ([exn:fail? void]) (close-output-port out3)))))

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
            (check-true (< elapsed 7500)))
          (lambda ()
            (with-handlers ([exn:fail? void]) (close-input-port in4))
            (with-handlers ([exn:fail? void]) (close-output-port out4)))))

      ;; 9. Repeated successive requests after all error conditions
      (for ([_ (in-range 5)])
        (define r (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
        (define-values (_h b) (split-http-response r))
        (check-equal? b expected-index))

      ;; 10. Graceful SIGINT shutdown and port release
      (stop-server-gracefully proc out err)
      (define relisten (tcp-listen p 4 #t "127.0.0.1"))
      (dynamic-wind void void (lambda () (tcp-close relisten))))
    (lambda ()
      (when (eq? (subprocess-status proc) 'running)
        (subprocess-kill proc #t)
        (subprocess-wait proc))
      (unless (port-closed? out) (close-input-port out))
      (unless (port-closed? err) (close-input-port err)))))

(test-case "Integration B/C/D/E: HTML fidelity, live updates, file isolation, and large-write backpressure"
  (define doc-root (make-tmp-dir "mdl-docroot-~a"))
  (define outside-dir (make-tmp-dir "mdl-outside-~a"))
  (define unreadable-file (build-path doc-root "about.html"))
  (dynamic-wind
    void
    (lambda ()
      ;; Initial rich HTML fixture with H1..H6, lists, links, fragments, DOCTYPE, entities, UTF-8, LF+CRLF
      (define v1-bytes
        (bytes-append
         #"<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Test</title></head><body>\r\n"
         #"<h1>H1!</h1><h2>H2</h2><h3>H3</h3><h4>H4</h4><h5>H5</h5><h6>H6</h6>\n"
         #"<ul><li>One</li></ul><ol><li>Two</li></ol>\n"
         #"<a href=\"/about.html\">About</a> <a href=\"https://example.org\">Ext</a> <a href=\"#top\">Top</a>\n"
         (string->bytes/utf-8 "<p>&amp; &lt; &copy; — æ ø å é 🚀</p>\r\n")
         #"</body></html>\n"))
      (define index-path (build-path doc-root "index.html"))
      (display-to-file v1-bytes index-path #:exists 'replace)
      (display-to-file #"<html><body>About</body></html>" unreadable-file #:exists 'replace)

      (define-values (proc out err) (start-server-process #:port 0 #:doc-root doc-root))
      (dynamic-wind
        void
        (lambda ()
          (define pid-before (subprocess-pid proc))
          (define-values (host p) (wait-for-readiness proc out err))

          ;; B: Rich HTML byte-for-byte + exact Content-Length
          (define r1 (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (h1 b1) (split-http-response r1))
          (check-regexp-match (regexp (format "Content-Length: ~a\r\n" (bytes-length v1-bytes))) h1)
          (check-equal? b1 v1-bytes)

          ;; C: Live update without restarting server (same PID)
          (define v2-bytes (string->bytes/utf-8 "<!DOCTYPE html><h1>Updated æøå!</h1>"))
          (define tmp-new (build-path doc-root ".index.tmp"))
          (display-to-file v2-bytes tmp-new #:exists 'replace)
          (rename-file-or-directory tmp-new index-path #t)
          (check-equal? (subprocess-pid proc) pid-before)
          (define r2 (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (h2 b2) (split-http-response r2))
          (check-regexp-match (regexp (format "Content-Length: ~a\r\n" (bytes-length v2-bytes))) h2)
          (check-equal? b2 v2-bytes)

          ;; B: 0-byte empty file
          (display-to-file #"" index-path #:exists 'replace)
          (define rempty (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (hempty bempty) (split-http-response rempty))
          (check-regexp-match #rx"Content-Length: 0\r\n" hempty)
          (check-equal? bempty #"")

          ;; D: File isolation — traversal, encoded traversal, source/git paths -> 404
          (for ([bad-path (in-list '("/../src/http.mdl"
                                     "/%2e%2e/src/http.mdl"
                                     "/src/http.mdl"
                                     "/.git/HEAD"
                                     "/missing-route"))])
            (define req (string->bytes/utf-8 (format "GET ~a HTTP/1.1\r\nHost: localhost\r\n\r\n" bad-path)))
            (define r (raw-http-exchange host p req))
            (define-values (h _b) (split-http-response r))
            (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" h))

          ;; D: Missing mapped file -> 404
          (delete-file index-path)
          (define rmiss (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (hmiss _bmiss) (split-http-response rmiss))
          (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" hmiss)

          ;; D: Oversized (> 1 MiB) -> 500 without leaking path
          (display-to-file (make-bytes (+ 1048576 1) 65) index-path #:exists 'replace)
          (define roversize (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (hoversize boversize) (split-http-response roversize))
          (check-regexp-match #rx"^HTTP/1\\.1 500 Internal Server Error\r\n" hoversize)
          (check-false (regexp-match? (regexp (regexp-quote (path->string doc-root))) boversize))
          (delete-file index-path)

          ;; D: Invalid UTF-8 -> 500
          (display-to-file #"\xff\xfe\xfd" index-path #:exists 'replace)
          (define rbadu (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (hbadu _bbadu) (split-http-response rbadu))
          (check-regexp-match #rx"^HTTP/1\\.1 500 Internal Server Error\r\n" hbadu)
          (delete-file index-path)

          ;; D: Symlink escaping doc-root -> 500
          (display-to-file #"secret-data" (build-path outside-dir "secret.html") #:exists 'replace)
          (make-file-or-directory-link (build-path outside-dir "secret.html") index-path)
          (define rsym (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (hsym _bsym) (split-http-response rsym))
          (check-regexp-match #rx"^HTTP/1\\.1 500 Internal Server Error\r\n" hsym)
          (delete-file index-path)

          ;; D: Directory at mapped target -> 500
          (make-directory index-path)
          (define rdir (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
          (define-values (hdir _bdir) (split-http-response rdir))
          (check-regexp-match #rx"^HTTP/1\\.1 500 Internal Server Error\r\n" hdir)
          (delete-directory index-path)

          ;; D: FIFO (named pipe) at mapped target -> 500 without blocking
          (define mkfifo-exe (find-executable-path "mkfifo"))
          (when mkfifo-exe
            (check-true (system* mkfifo-exe (path->string index-path)))
            (define rfifo (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n" 3))
            (define-values (hfifo _bfifo) (split-http-response rfifo))
            (check-regexp-match #rx"^HTTP/1\\.1 500 Internal Server Error\r\n" hfifo)
            (delete-file index-path))

          ;; D: Unreadable file (chmod 000 when running non-root) -> 500 without leaking path
          (define chmod-exe (find-executable-path "chmod"))
          (when chmod-exe
            (system* chmod-exe "000" (path->string unreadable-file))
            ;; Only assert 500 if OS actually denies read (non-root)
            (when (with-handlers ([exn:fail:filesystem? (lambda (_) #t)])
                    (call-with-input-file unreadable-file (lambda (_) #f)))
              (define runread (raw-http-exchange host p #"GET /about.html HTTP/1.1\r\nHost: localhost\r\n\r\n"))
              (define-values (hunread bunread) (split-http-response runread))
              (check-regexp-match #rx"^HTTP/1\\.1 500 Internal Server Error\r\n" hunread)
              (check-false (regexp-match? (regexp (regexp-quote (path->string doc-root))) bunread)))
            (system* chmod-exe "644" (path->string unreadable-file))
            ;; Also confirm server still serves valid GET after all errors
            (display-to-file #"ok" index-path #:exists 'replace)
            (define rok (raw-http-exchange host p #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
            (define-values (_hok bok) (split-http-response rok))
            (check-equal? bok #"ok"))

          (stop-server-gracefully proc out err))
        (lambda ()
          (when (eq? (subprocess-status proc) 'running)
            (subprocess-kill proc #t)
            (subprocess-wait proc))
          (unless (port-closed? out) (close-input-port out))
          (unless (port-closed? err) (close-input-port err)))))
    (lambda ()
      (with-handlers ([exn:fail? void])
        (when (file-exists? unreadable-file)
          (file-or-directory-permissions unreadable-file #o644)))
      (delete-directory/files doc-root)
      (delete-directory/files outside-dir))))

(test-case "Integration E: HTTP server recovers from stalled-reader write backpressure timeout"
  ;; Controlled 8 MiB fixture exceeds Linux loopback SO_SNDBUF+SO_RCVBUF so
  ;; START-SERVER -> APP-HANDLE-REQUEST -> TCP-WRITE triggers WRITE-TIMEOUT.
  (define doc-root (make-tmp-dir "mdl-bp-doc-~a"))
  (define-values (out-in out-out) (make-pipe))
  (define bridge (make-tcp-bridge))
  (define ctx (make-mdl-context #:output-port out-out))
  (define cust (make-custodian))
  (define ci1 #f)
  (define co1 #f)
  (dynamic-wind
    void
    (lambda ()
      (display-to-file (make-bytes (* 8 1024 1024) 65) (build-path doc-root "index.html") #:exists 'replace)
      (display-to-file #"<html><body><h1>Recovered</h1></body></html>"
                       (build-path doc-root "about.html") #:exists 'replace)
      (define server-thread
        (parameterize ([current-custodian cust])
          (thread
           (lambda ()
             (dynamic-wind
               void
               (lambda ()
                 (with-handlers ([exn:break? void])
                   (call-with-mdl-context
                    ctx
                    (lambda ()
                      (install-tcp-subrs! bridge)
                      (install-clock-subrs!)
                      (install-file-subrs! doc-root)
                      (load-mdl-file! http-mdl-path)
                      (load-mdl-file! app-mdl-path)
                      (load-mdl-file! server-mdl-path)
                      ;; Override deadline & doc limit in this test context for fast deterministic backpressure
                      (mdl-setg! (mdl-atom "APP-MAX-DOC-BYTES") (* 8 1024 1024))
                      (mdl-setg! (mdl-atom "HTTP-WRITE-TIMEOUT-MS") 250)
                      (mdl-apply (mdl-atom "START-SERVER") "127.0.0.1" 0)))))
               (lambda () (tcp-bridge-close-all! bridge)))))))

      (define ready-line (read-line-timeout out-in 5))
      (check-true (string? ready-line))
      (define m (regexp-match #px"^MDL HTTP server listening on http://127\\.0\\.0\\.1:([0-9]+)$" ready-line))
      (check-not-false m)
      (define port (string->number (cadr m)))

      ;; Client 1 requests 8 MiB / and stops reading
      (define-values (in1 out1) (tcp-connect "127.0.0.1" port))
      (set! ci1 in1)
      (set! co1 out1)
      (write-bytes #"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n" out1)
      (flush-output out1)

      ;; Wait up to 3s for server to log write timeout without blocking
      (define log-line (read-line-timeout out-in 3))
      (check-equal? log-line "Write failed or timed out")

      ;; Client 2 succeeds immediately on the same running server
      (define r2 (raw-http-exchange "127.0.0.1" port #"GET /about.html HTTP/1.1\r\nHost: localhost\r\n\r\n" 5))
      (define-values (h2 b2) (split-http-response r2))
      (check-regexp-match #rx"^HTTP/1\\.1 200 OK\r\n" h2)
      (check-equal? b2 #"<html><body><h1>Recovered</h1></body></html>")

      (break-thread server-thread)
      (check-not-false (sync/timeout 3 server-thread))
      (define-values (lc cc) (tcp-bridge-stats bridge))
      (check-equal? lc 0)
      (check-equal? cc 0))
    (lambda ()
      (when ci1 (with-handlers ([exn:fail? void]) (close-input-port ci1)))
      (when co1 (with-handlers ([exn:fail? void]) (close-output-port co1)))
      (tcp-bridge-close-all! bridge)
      (custodian-shutdown-all cust)
      (with-handlers ([exn:fail? void]) (close-output-port out-out))
      (with-handlers ([exn:fail? void]) (close-input-port out-in))
      (delete-directory/files doc-root))))

(test-case "Integration: occupied port causes clear non-zero startup failure"
  (define blocker (tcp-listen 0 4 #t "127.0.0.1"))
  (define-values (_h occupied-port __ ___) (tcp-addresses blocker #t))
  (define proc #f)
  (define out #f)
  (define err #f)
  (dynamic-wind
    void
    (lambda ()
      (define-values (p o e) (start-server-process #:port occupied-port))
      (set! proc p)
      (set! out o)
      (set! err e)
      (define done (sync/timeout 10 proc))
      (check-not-false done "server should exit promptly on occupied port")
      (define status (subprocess-status proc))
      (define out-txt (read-available-bounded out 0.5))
      (define err-txt (read-available-bounded err 0.2))
      (check-not-equal? status 0)
      (check-regexp-match #rx"Failed to bind" (string-append out-txt err-txt)))
    (lambda ()
      (when (and proc (eq? (subprocess-status proc) 'running))
        (subprocess-kill proc #t)
        (sync/timeout 2 proc))
      (when (and out (not (port-closed? out))) (close-input-port out))
      (when (and err (not (port-closed? err))) (close-input-port err))
      (tcp-close blocker))))

(test-case "Integration: default port 9890 serves www/index.html byte-identically to curl and releases port"
  (ensure-port-free! "127.0.0.1" 9890)
  (define expected-index (file->bytes (build-path www-dir-path "index.html")))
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
        (check-equal? (get-output-bytes buf) expected-index))

      (stop-server-gracefully proc out err)
      (define relisten (tcp-listen 9890 4 #t "127.0.0.1"))
      (tcp-close relisten))
    (lambda ()
      (when (eq? (subprocess-status proc) 'running)
        (subprocess-kill proc #t)
        (subprocess-wait proc))
      (unless (port-closed? out) (close-input-port out))
      (unless (port-closed? err) (close-input-port err)))))
