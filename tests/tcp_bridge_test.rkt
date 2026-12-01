#lang racket/base

(require rackunit
         racket/tcp
         racket/port
         racket/path
         racket/file
         mdl/runtime/core
         "../src/tcp_bridge.rkt")

(define (make-test-context)
  (define out (open-output-string))
  (define ctx (make-mdl-context #:output-port out))
  (define bridge (make-tcp-bridge))
  (call-with-mdl-context ctx (lambda () (install-tcp-subrs! bridge)))
  (values ctx bridge out))

(test-case "Gate G2: MDL program controls TCP listen, accept, read, write, and close"
  (define-values (ctx bridge _out) (make-test-context))
  (define tmp-mdl (make-temporary-file "mdl-echo-~a.mdl" #f (or (getenv "TMPDIR") "/tmp")))
  (dynamic-wind
    void
    (lambda ()
      (display-to-file
       #<<MDL
#lang mdl
<DEFINE RUN-ECHO (PORT-CH)
  <PROG (L P C MSG)
    <SET L <TCP-LISTEN "127.0.0.1" 0>>
    <SET P <TCP-LISTENER-PORT .L>>
    <HOST-NOTIFY-PORT .P>
    <SET C <TCP-ACCEPT .L>>
    <SET MSG <TCP-READ .C 1024 2000>>
    <TCP-WRITE .C <STRING "MDL:" .MSG>>
    <TCP-CLOSE .C>
    <TCP-CLOSE-LISTENER .L>
    T>>
MDL
       tmp-mdl
       #:exists 'replace)

      (define port-ch (make-channel))
      (define server-thread
        (thread
         (lambda ()
           (call-with-mdl-context
            ctx
            (lambda ()
              (mdl-define-subr! (mdl-atom "HOST-NOTIFY-PORT")
                                (lambda (p) (channel-put port-ch p) (mdl-root-atom "T")))
              (load-mdl-file! tmp-mdl)
              (mdl-apply (mdl-atom "RUN-ECHO") 0))))))

      (define port (sync/timeout 5 port-ch))
      (check-true (exact-positive-integer? port))

      (define-values (in out) (tcp-connect "127.0.0.1" port))
      (write-string "ping!" out)
      (flush-output out)
      (define reply (port->string in))
      (close-input-port in)
      (close-output-port out)

      (check-equal? reply "MDL:ping!")
      (check-not-false (sync/timeout 5 server-thread))

      (define-values (lc cc) (tcp-bridge-stats bridge))
      (check-equal? lc 0)
      (check-equal? cc 0))
    (lambda ()
      (tcp-bridge-close-all! bridge)
      (delete-file tmp-mdl))))

(test-case "TCP-LISTEN returns #FALSE on occupied port"
  (define-values (ctx bridge _out) (make-test-context))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l1 (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (check-equal? (mdl-atom-pname (mdl-type l1)) "TCP-LISTENER")
         (define p1 (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l1))
         (define l2 (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" p1))
         (check-true (mdl-false? l2))
         (check-equal? (car (mdl-false-payload l2)) "LISTEN-FAILED")
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l1)
         (void))))
    (lambda () (tcp-bridge-close-all! bridge))))

(test-case "TCP-READ handles timeout, EOF, and non-UTF8 bytes; TCP-WRITE handles closed peer"
  (define-values (ctx bridge _out) (make-test-context))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (define p (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))
         (define client-thread
           (thread
            (lambda ()
              (define-values (in out) (tcp-connect "127.0.0.1" p))
              (sleep 0.15)
              ;; Send raw invalid UTF-8 bytes + ASCII
              (write-bytes #"\xff\xfeHI" out)
              (flush-output out)
              (close-output-port out)
              (close-input-port in))))
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))
         (check-equal? (mdl-atom-pname (mdl-type conn)) "TCP-CONN")

         ;; Short timeout triggers TIMEOUT
         (define r1 (mdl-apply (mdl-atom "TCP-READ") conn 64 20))
         (check-true (mdl-false? r1))
         (check-equal? (mdl-false-payload r1) '("TIMEOUT"))

         ;; Next read gets raw latin-1 mapped string
         (define r2 (mdl-apply (mdl-atom "TCP-READ") conn 64 1000))
         (check-equal? r2 "\u00ff\u00feHI")

         ;; Next read sees EOF -> ""
         (define r3 (mdl-apply (mdl-atom "TCP-READ") conn 64 1000))
         (check-equal? r3 "")

         (sync client-thread)
         ;; Idempotent close
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE") conn) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE") conn) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l) (mdl-root-atom "T"))
         (void))))
    (lambda () (tcp-bridge-close-all! bridge))))

(test-case "TCP-WRITE returns #FALSE on closed peer without crashing"
  (define-values (ctx bridge _out) (make-test-context))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (define p (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))
         (define-values (in out) (tcp-connect "127.0.0.1" p))
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))
         (close-input-port in)
         (close-output-port out)
         ;; Writing enough bytes after peer close triggers RST/EPIPE -> #FALSE ("WRITE-FAILED" ...)
         (define big (make-string 131072 #\A))
         (define res
           (let loop ([i 0])
             (define r (mdl-apply (mdl-atom "TCP-WRITE") conn big))
             (cond [(mdl-false? r) r]
                   [(>= i 10) r]
                   [else (sleep 0.01) (loop (add1 i))])))
         (check-true (mdl-false? res))
         (check-equal? (car (mdl-false-payload res)) "WRITE-FAILED")
         (mdl-apply (mdl-atom "TCP-CLOSE") conn)
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l)
         (void))))
    (lambda () (tcp-bridge-close-all! bridge))))

(test-case "F01/F03: TCP-WRITE rejects non-byte chars (>255) and enforces bounded write deadline"
  (define-values (ctx bridge _out) (make-test-context))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (define p (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))
         (define-values (in out) (tcp-connect "127.0.0.1" p))
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))

         ;; Non-byte character (> 255) raises encoding error rather than corrupting wire bytes
         (check-exn #rx"byte-range characters"
                    (lambda () (mdl-apply (mdl-atom "TCP-WRITE") conn "A\u0100")))

         ;; Latin-1 UTF-8 byte-string writes losslessly
         (define utf8-bytes (string->bytes/utf-8 "æøå"))
         (define latin1-str (bytes->string/latin-1 utf8-bytes))
         (check-equal? (mdl-apply (mdl-atom "TCP-WRITE") conn latin1-str 1000) (mdl-root-atom "T"))
         (check-equal? (read-bytes (bytes-length utf8-bytes) in) utf8-bytes)

         ;; Backpressure: peer stops reading while server writes 16 MiB with 120 ms deadline
         (define big-chunk (make-string (* 16 1024 1024) #\X))
         (define start-ms (current-inexact-monotonic-milliseconds))
         (define wres (mdl-apply (mdl-atom "TCP-WRITE") conn big-chunk 120))
         (define elapsed-ms (- (current-inexact-monotonic-milliseconds) start-ms))
         (check-true (mdl-false? wres))
         (check-equal? (mdl-false-payload wres) '("WRITE-TIMEOUT"))
         (check-true (< elapsed-ms 2000) (format "write timeout took too long: ~a ms" elapsed-ms))

         ;; Closing timed-out connection does not block
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE") conn) (mdl-root-atom "T"))
         (close-input-port in)
         (close-output-port out)
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l)
         (void))))
    (lambda () (tcp-bridge-close-all! bridge))))

(test-case "Handle type safety rejects mismatched handle types and closed handles"
  (define-values (ctx bridge _out) (make-test-context))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (check-exn #rx"expected TCP-CONN handle"
                    (lambda () (mdl-apply (mdl-atom "TCP-READ") l 16 10)))
         (check-exn #rx"expected TCP-CONN handle"
                    (lambda () (mdl-apply (mdl-atom "TCP-WRITE") l "x")))
         (check-exn #rx"expected TCP-CONN handle"
                    (lambda () (mdl-apply (mdl-atom "TCP-CLOSE") l)))
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l)
         (check-exn #rx"closed TCP-LISTENER handle"
                    (lambda () (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))))))
    (lambda () (tcp-bridge-close-all! bridge))))
