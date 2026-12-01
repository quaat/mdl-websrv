#lang racket/base

(require rackunit
         racket/path
         racket/file
         racket/runtime-path
         mdl/runtime/core
         "../src/tcp_bridge.rkt"
         "../src/host_ext.rkt")

(define-runtime-path http-mdl-path "../src/http.mdl")
(define-runtime-path app-mdl-path "../src/app.mdl")
(define-runtime-path www-dir-path "../www")

(define (make-http-ctx)
  (define ctx (make-mdl-context #:output-port (open-output-string)))
  (call-with-mdl-context ctx (lambda () (load-mdl-file! http-mdl-path)))
  ctx)

(define (mdl-str val)
  (mdl-string-snapshot 'test val "expected MDL STRING"))

(test-case "HTTP-BUILD-RESPONSE formats CRLF headers, byte Content-Length, and HEAD mode"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (define utf8-body (bytes->string/latin-1 (string->bytes/utf-8 "Hello æøå!")))
     (check-equal? (string-length utf8-body) 13)
     (define resp
       (mdl-apply (mdl-atom "HTTP-BUILD-RESPONSE")
                  "200 OK"
                  "text/html; charset=utf-8"
                  utf8-body
                  "Cache-Control: no-store\r\n"))
     (check-equal?
      resp
      (string-append
       "HTTP/1.1 200 OK\r\n"
       "Content-Type: text/html; charset=utf-8\r\n"
       "Content-Length: 13\r\n"
       "Cache-Control: no-store\r\n"
       "Connection: close\r\n"
       "\r\n"
       utf8-body))

     ;; HEAD mode preserves Content-Length: 13 and omits body
     (define head-resp
       (mdl-apply (mdl-atom "HTTP-BUILD-RESPONSE")
                  "200 OK"
                  "text/html; charset=utf-8"
                  utf8-body
                  "Cache-Control: no-store\r\n"
                  (mdl-root-atom "T")))
     (check-equal?
      head-resp
      (string-append
       "HTTP/1.1 200 OK\r\n"
       "Content-Type: text/html; charset=utf-8\r\n"
       "Content-Length: 13\r\n"
       "Cache-Control: no-store\r\n"
       "Connection: close\r\n"
       "\r\n"))
     (void))))

(test-case "HTTP-PARSE-REQUEST supports RFC 9110 tokens, case-insensitive headers, query split, HTTP/1.0 & HTTP/1.1"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (define v1
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "GET /index.html?v=2&x=1 HTTP/1.1\r\nHoSt: localhost:9890\r\nX-Custom_1:  val\t \r\n\r\n"))
     (check-equal? (mdl-str (mdl-nth v1 1)) "GET")
     (check-equal? (mdl-str (mdl-nth v1 2)) "/index.html?v=2&x=1")
     (check-equal? (mdl-str (mdl-nth v1 3)) "/index.html")
     (check-equal? (mdl-str (mdl-nth v1 4)) "v=2&x=1")
     (check-equal? (mdl-str (mdl-nth v1 5)) "HTTP/1.1")
     (check-equal? (mdl-str (mdl-apply (mdl-atom "HTTP-HEADER-VALUE") (mdl-nth v1 6) "host"))
                   "localhost:9890")
     (check-equal? (mdl-str (mdl-apply (mdl-atom "HTTP-HEADER-VALUE") (mdl-nth v1 6) "x-custom_1"))
                   "val")

     ;; Custom RFC 9110 tchar method (not restricted to A-Z)
     (define v-custom
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "M-SEARCH / HTTP/1.1\r\nHost: [::1]:9890\r\nContent-Length: 0\r\n\r\n"))
     (check-equal? (mdl-str (mdl-nth v-custom 1)) "M-SEARCH")

     ;; Lowercase 'get' is a syntactically valid token method (distinct from GET -> 405 later)
     (define v-lower
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "get / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
     (check-equal? (mdl-str (mdl-nth v-lower 1)) "get")

     ;; HTTP/1.0 does not require Host
     (define v10
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "HEAD /about.html HTTP/1.0\r\n\r\n"))
     (check-equal? (mdl-str (mdl-nth v10 1)) "HEAD")
     (check-equal? (mdl-str (mdl-nth v10 3)) "/about.html")
     (check-equal? (mdl-str (mdl-nth v10 5)) "HTTP/1.0")
     (void))))

(test-case "HTTP-PARSE-REQUEST rejects invalid Host, obs-fold, bad tokens, fragments, and unsupported framing"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     ;; Bad requests -> BAD-REQUEST / INCOMPLETE
     (for ([bad (in-list
                 '(""
                   "GET / HTTP/1.1\r\nHost: localhost\r\n"
                   "\r\n\r\n"
                   "GARBAGE\r\n\r\n"
                   "GET /\r\n\r\n"
                   "GET  / HTTP/1.1\r\nHost: localhost\r\n\r\n"
                   "GET /  HTTP/1.1\r\nHost: localhost\r\n\r\n"
                   "GET / HTTP/1.1 \r\nHost: localhost\r\n\r\n"
                   "GET / HTTP/2.0\r\nHost: localhost\r\n\r\n"
                   "GET /#frag HTTP/1.1\r\nHost: localhost\r\n\r\n"
                   "GET index.html HTTP/1.1\r\nHost: localhost\r\n\r\n"
                   ;; Missing Host in HTTP/1.1
                   "GET / HTTP/1.1\r\n\r\n"
                   ;; Duplicate Host
                   "GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n"
                   ;; Invalid Host values
                   "GET / HTTP/1.1\r\nHost:\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: bad host\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: user@localhost\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost:abc\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost:\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost:99999\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: [1.2.3]\r\n\r\n"
                   "GET / HTTP/1.0\r\nHost: bad host\r\n\r\n"
                   ;; Obsolete line folding (obs-fold)
                   "GET / HTTP/1.1\r\nHost: localhost\r\n folded: x\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\n\tfolded: x\r\n\r\n"
                   ;; Invalid header names / values
                   "GET / HTTP/1.1\r\nHost: localhost\r\nBad(Name): val\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\nBad Name: val\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\n: val\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\nX-Bad: a\nb\r\n\r\n"
                   ;; Framing conflicts / invalid Content-Length
                   "GET / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\nContent-Length: 0\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\nContent-Length: -1\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\nContent-Length: abc\r\n\r\n"
                   "GET / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\nContent-Length: 0\r\n\r\n"
                   "\u00ff\u00fe / HTTP/1.1\r\nHost: localhost\r\n\r\n"))])
       (define res (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST") bad))
       (check-true (mdl-false? res) (format "expected #FALSE for ~s" bad)))

     ;; Specific framing failure reasons
     (define te (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                           "HEAD / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n"))
     (check-equal? (mdl-false-payload te) '("UNSUPPORTED-TE" "HEAD"))

     (define cl (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                           "POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello"))
     (check-equal? (mdl-false-payload cl) '("UNSUPPORTED-BODY" "POST"))

     (define upg (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                            "GET / HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\n\r\n"))
     (check-equal? (mdl-false-payload upg) '("UNSUPPORTED-UPGRADE" "GET"))
     (void))))

(test-case "HTTP-PARSE-REQUEST enforces exact 8192-byte header boundary"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (define prefix "GET / HTTP/1.1\r\nHost: localhost\r\nX-Pad: ")
     (define suffix "\r\n\r\n")
     (define fixed (+ (string-length prefix) (string-length suffix)))
     ;; 8191 bytes -> PASS
     (define req-8191 (string-append prefix (make-string (- 8191 fixed) #\a) suffix))
     (check-equal? (string-length req-8191) 8191)
     (check-false (mdl-false? (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST") req-8191)))

     ;; 8192 bytes -> PASS
     (define req-8192 (string-append prefix (make-string (- 8192 fixed) #\a) suffix))
     (check-equal? (string-length req-8192) 8192)
     (check-false (mdl-false? (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST") req-8192)))

     ;; 8193 bytes -> HEADER-TOO-LARGE
     (define req-8193 (string-append prefix (make-string (- 8193 fixed) #\a) suffix))
     (check-equal? (string-length req-8193) 8193)
     (define r8193 (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST") req-8193))
     (check-equal? (mdl-false-payload r8193) '("HEADER-TOO-LARGE"))
     (void))))

(test-case "APP-HANDLE-REQUEST routes /, /index.html, /about.html, HEAD, 404, and 405"
  (define ctx (make-mdl-context #:output-port (open-output-string)))
  (call-with-mdl-context
   ctx
   (lambda ()
     (install-file-subrs! www-dir-path)
     (load-mdl-file! http-mdl-path)
     (load-mdl-file! app-mdl-path)
     (define expected-index (bytes->string/latin-1 (file->bytes (build-path www-dir-path "index.html"))))
     (define expected-about (bytes->string/latin-1 (file->bytes (build-path www-dir-path "about.html"))))

     (define req1 (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                             "GET /index.html?v=2 HTTP/1.1\r\nHost: localhost\r\n\r\n"))
     (define resp1 (mdl-apply (mdl-atom "APP-HANDLE-REQUEST") req1))
     (check-true (regexp-match? #rx"^HTTP/1\\.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n" resp1))
     (check-true (regexp-match? #rx"\r\nCache-Control: no-store\r\n" resp1))
     (check-true (regexp-match? (regexp (regexp-quote expected-index)) resp1))

     (define req-about (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                                  "GET /about.html HTTP/1.1\r\nHost: localhost\r\n\r\n"))
     (define resp-about (mdl-apply (mdl-atom "APP-HANDLE-REQUEST") req-about))
     (check-true (regexp-match? (regexp (regexp-quote expected-about)) resp-about))

     (define req-post (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                                 "POST / HTTP/1.1\r\nHost: localhost\r\n\r\n"))
     (define resp-post (mdl-apply (mdl-atom "APP-HANDLE-REQUEST") req-post))
     (check-regexp-match #rx"^HTTP/1\\.1 405 Method Not Allowed\r\n.*\r\nAllow: GET, HEAD\r\n" resp-post)

     (define req-404 (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                                "GET /nope HTTP/1.1\r\nHost: localhost\r\n\r\n"))
     (define resp-404 (mdl-apply (mdl-atom "APP-HANDLE-REQUEST") req-404))
     (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" resp-404)
     (void))))
