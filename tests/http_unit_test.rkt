#lang racket/base

(require rackunit
         racket/path
         racket/runtime-path
         mdl/runtime/core
         "../src/tcp_bridge.rkt")

(define-runtime-path http-mdl-path "../src/http.mdl")

(define (make-http-ctx)
  (define ctx (make-mdl-context #:output-port (open-output-string)))
  (call-with-mdl-context ctx (lambda () (load-mdl-file! http-mdl-path)))
  ctx)

(test-case "HTTP-BUILD-RESPONSE formats CRLF headers and computes Content-Length"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (define resp (mdl-apply (mdl-atom "HTTP-BUILD-RESPONSE") "200 OK" "hello from MDL"))
     (check-equal?
      resp
      (string-append
       "HTTP/1.1 200 OK\r\n"
       "Content-Type: text/plain; charset=utf-8\r\n"
       "Content-Length: 14\r\n"
       "Connection: close\r\n"
       "\r\n"
       "hello from MDL"))
     (define resp-405
       (mdl-apply (mdl-atom "HTTP-BUILD-RESPONSE")
                  "405 Method Not Allowed"
                  "Method Not Allowed"
                  "Allow: GET\r\n"))
     (check-equal?
      resp-405
      (string-append
       "HTTP/1.1 405 Method Not Allowed\r\n"
       "Content-Type: text/plain; charset=utf-8\r\n"
       "Content-Length: 18\r\n"
       "Allow: GET\r\n"
       "Connection: close\r\n"
       "\r\n"
       "Method Not Allowed"))
     (void))))

(define (mdl-str val)
  (mdl-string-snapshot 'test val "expected MDL STRING"))

(test-case "HTTP-PARSE-REQUEST accepts valid HTTP/1.1 and HTTP/1.0 requests"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (define v1
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "GET / HTTP/1.1\r\nHost: localhost:9890\r\nAccept: */*\r\n\r\n"))
     (check-equal? (mdl-str (mdl-nth v1 1)) "GET")
     (check-equal? (mdl-str (mdl-nth v1 2)) "/")
     (check-equal? (mdl-str (mdl-nth v1 3)) "HTTP/1.1")

     (define v2
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "GET /unknown HTTP/1.0\r\n\r\n"))
     (check-equal? (mdl-str (mdl-nth v2 1)) "GET")
     (check-equal? (mdl-str (mdl-nth v2 2)) "/unknown")
     (check-equal? (mdl-str (mdl-nth v2 3)) "HTTP/1.0")

     (define v3
       (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST")
                  "GET / HTTP/1.1\r\nX-Empty:\r\nX-Tab: a\tb\r\n\r\nignored-body"))
     (check-equal? (mdl-str (mdl-nth v3 1)) "GET")
     (check-equal? (mdl-str (mdl-nth v3 2)) "/")
     (check-equal? (mdl-str (mdl-nth v3 3)) "HTTP/1.1")
     (void))))

(test-case "HTTP-PARSE-REQUEST rejects incomplete and malformed requests"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (for ([bad (in-list
                 '(""
                   "GET / HTTP/1.1\r\n"
                   "\r\n\r\n"
                   "GARBAGE\r\n\r\n"
                   "GET /\r\n\r\n"
                   "GET  / HTTP/1.1\r\n\r\n"
                   "GET /  HTTP/1.1\r\n\r\n"
                   "GET / HTTP/1.1 \r\n\r\n"
                   "GET / HTTP/2.0\r\n\r\n"
                   "get / HTTP/1.1\r\n\r\n"
                   "GET index.html HTTP/1.1\r\n\r\n"
                   "GET / HTTP/1.1\r\nBadHeaderNoColon\r\n\r\n"
                   "GET / HTTP/1.1\r\nBad Name: val\r\n\r\n"
                   "GET / HTTP/1.1\r\n: val\r\n\r\n"
                   "GET / HTTP/1.1\r\nX-Bad: a\nb\r\n\r\n"
                   "\u00ff\u00fe / HTTP/1.1\r\n\r\n"))])
       (define res (mdl-apply (mdl-atom "HTTP-PARSE-REQUEST") bad))
       (check-true (mdl-false? res) (format "expected #FALSE for ~s" bad)))
     (void))))

(test-case "HTTP-DISPATCH handles 200, 404, 405 (with Allow: GET), and 400"
  (define ctx (make-http-ctx))
  (call-with-mdl-context
   ctx
   (lambda ()
     (check-equal?
      (mdl-apply (mdl-atom "HTTP-DISPATCH") "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
      (string-append
       "HTTP/1.1 200 OK\r\n"
       "Content-Type: text/plain; charset=utf-8\r\n"
       "Content-Length: 14\r\n"
       "Connection: close\r\n"
       "\r\n"
       "hello from MDL"))

     (check-equal?
      (mdl-apply (mdl-atom "HTTP-DISPATCH") "GET / HTTP/1.0\r\n\r\n")
      (string-append
       "HTTP/1.1 200 OK\r\n"
       "Content-Type: text/plain; charset=utf-8\r\n"
       "Content-Length: 14\r\n"
       "Connection: close\r\n"
       "\r\n"
       "hello from MDL"))

     (define r404 (mdl-apply (mdl-atom "HTTP-DISPATCH") "GET /unknown HTTP/1.1\r\nHost: x\r\n\r\n"))
     (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" r404)

     (define r404-post (mdl-apply (mdl-atom "HTTP-DISPATCH") "POST /unknown HTTP/1.1\r\nHost: x\r\n\r\n"))
     (check-regexp-match #rx"^HTTP/1\\.1 404 Not Found\r\n" r404-post)

     (for ([m (in-list '("POST" "PUT" "DELETE" "HEAD"))])
       (define r405
         (mdl-apply (mdl-atom "HTTP-DISPATCH") (format "~a / HTTP/1.1\r\nHost: x\r\n\r\n" m)))
       (check-regexp-match #rx"^HTTP/1\\.1 405 Method Not Allowed\r\n" r405)
       (check-regexp-match #rx"\r\nAllow: GET\r\n" r405))

     (define r400 (mdl-apply (mdl-atom "HTTP-DISPATCH") "NOT_HTTP\r\n\r\n"))
     (check-regexp-match #rx"^HTTP/1\\.1 400 Bad Request\r\n" r400)
     (void))))
