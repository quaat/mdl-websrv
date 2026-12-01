#lang racket/base

;; Thin CLI launcher for the MDL HTTP server.
;; All HTTP parsing, dispatch, response construction, and server loop live in MDL.

(require racket/cmdline
         racket/path
         racket/runtime-path
         mdl/runtime/core
         "tcp_bridge.rkt"
         "host_ext.rkt")

(define-runtime-path here ".")

(define (run-server host port)
  (file-stream-buffer-mode (current-output-port) 'line)
  (file-stream-buffer-mode (current-error-port) 'line)
  (define cust (make-custodian))
  (define bridge (make-tcp-bridge))
  (define result-ok? #t)
  (parameterize ([current-custodian cust])
    (define ctx (make-mdl-context #:output-port (current-output-port)))
    (dynamic-wind
      void
      (lambda ()
        (with-handlers ([exn:break?
                         (lambda (_e)
                           (displayln "Shutting down MDL HTTP server...")
                           (set! result-ok? #t))])
          (call-with-mdl-context
           ctx
           (lambda ()
             (install-tcp-subrs! bridge)
             (install-clock-subrs!)
             (load-mdl-file! (build-path here "http.mdl"))
             (load-mdl-file! (build-path here "server.mdl"))
             (define ok (mdl-apply (mdl-atom "START-SERVER") host port))
             (when (mdl-false? ok)
               (set! result-ok? #f))))))
      (lambda ()
        (tcp-bridge-close-all! bridge)
        (custodian-shutdown-all cust))))
  (exit (if result-ok? 0 1)))

(module+ main
  (define host "127.0.0.1")
  (define port 9890)
  (command-line
   #:program "mdl-websrv"
   #:once-each
   [("--host") h "Bind host (default: 127.0.0.1)" (set! host h)]
   [("--port") p "Bind port (default: 9890)"
    (define n (string->number p))
    (unless (and (exact-integer? n) (<= 0 n 65535))
      (raise-user-error 'mdl-websrv "invalid port ~a (expected 0..65535)" p))
    (set! port n)])
  (run-server host port))
