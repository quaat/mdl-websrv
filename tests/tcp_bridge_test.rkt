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

(define (read-all-bytes-bounded in [timeout-sec 5])
  (define deadline (+ (current-inexact-monotonic-milliseconds) (* timeout-sec 1000)))
  (define buf (make-bytes 4096))
  (define out (open-output-bytes))
  (let loop ()
    (define rem-sec (/ (- deadline (current-inexact-monotonic-milliseconds)) 1000.0))
    (when (<= rem-sec 0)
      (fail (format "bounded read timed out after ~a s" timeout-sec)))
    (unless (sync/timeout rem-sec in)
      (fail (format "socket read timed out after ~a s" timeout-sec)))
    (define n (read-bytes-avail! buf in))
    (cond
      [(eof-object? n) (get-output-bytes out)]
      [else (write-bytes buf out 0 n) (loop)])))

(define (read-exact-bytes-bounded in count [timeout-sec 5])
  (define deadline (+ (current-inexact-monotonic-milliseconds) (* timeout-sec 1000)))
  (define out (open-output-bytes))
  (let loop ([remaining count])
    (cond
      [(<= remaining 0) (get-output-bytes out)]
      [else
       (define rem-sec (/ (- deadline (current-inexact-monotonic-milliseconds)) 1000.0))
       (when (<= rem-sec 0)
         (fail (format "bounded exact read timed out after ~a s" timeout-sec)))
       (unless (sync/timeout rem-sec in)
         (fail (format "socket read timed out after ~a s" timeout-sec)))
       (define chunk (read-bytes remaining in))
       (when (eof-object? chunk)
         (fail "unexpected EOF during bounded exact read"))
       (write-bytes chunk out)
       (loop (- remaining (bytes-length chunk)))])))

(test-case "Gate G2: MDL program controls TCP listen, accept, read, write, and close"
  (define-values (ctx bridge _out) (make-test-context))
  (define tmp-mdl (make-temporary-file "mdl-echo-~a.mdl" #f (or (getenv "TMPDIR") "/tmp")))
  (define in #f)
  (define out #f)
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

      (define-values (ci co) (tcp-connect "127.0.0.1" port))
      (set! in ci)
      (set! out co)
      (write-string "ping!" out)
      (flush-output out)
      (define reply (bytes->string/utf-8 (read-all-bytes-bounded in 5)))

      (check-equal? reply "MDL:ping!")
      (check-not-false (sync/timeout 5 server-thread))

      (define-values (lc cc) (tcp-bridge-stats bridge))
      (check-equal? lc 0)
      (check-equal? cc 0))
    (lambda ()
      (when in (with-handlers ([exn:fail? void]) (close-input-port in)))
      (when out (with-handlers ([exn:fail? void]) (close-output-port out)))
      (tcp-bridge-close-all! bridge)
      (when (file-exists? tmp-mdl) (delete-file tmp-mdl)))))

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

(test-case "TCP-READ handles timeout, EOF, and non-UTF8 bytes"
  (define-values (ctx bridge _out) (make-test-context))
  (define ci #f)
  (define co #f)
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
              (set! ci in)
              (set! co out)
              (sleep 0.15)
              (write-bytes #"\xff\xfeHI" out)
              (flush-output out)
              (close-output-port out)
              (close-input-port in))))
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))
         (check-equal? (mdl-atom-pname (mdl-type conn)) "TCP-CONN")

         (define r1 (mdl-apply (mdl-atom "TCP-READ") conn 64 20))
         (check-true (mdl-false? r1))
         (check-equal? (mdl-false-payload r1) '("TIMEOUT"))

         (define r2 (mdl-apply (mdl-atom "TCP-READ") conn 64 1000))
         (check-equal? r2 "\u00ff\u00feHI")

         (define r3 (mdl-apply (mdl-atom "TCP-READ") conn 64 1000))
         (check-equal? r3 "")

         (check-not-false (sync/timeout 5 client-thread))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE") conn) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE") conn) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l) (mdl-root-atom "T"))
         (void))))
    (lambda ()
      (when ci (with-handlers ([exn:fail? void]) (close-input-port ci)))
      (when co (with-handlers ([exn:fail? void]) (close-output-port co)))
      (tcp-bridge-close-all! bridge))))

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

(test-case "TCP-WRITE returns #FALSE on closed peer without crashing"
  (define-values (ctx bridge _out) (make-test-context))
  (define ci #f)
  (define co #f)
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (define p (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))
         (define-values (in out) (tcp-connect "127.0.0.1" p))
         (set! ci in)
         (set! co out)
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))
         (close-input-port in)
         (close-output-port out)
         (define big (make-string 131072 #\A))
         (define res
           (let loop ([i 0])
             (define r (mdl-apply (mdl-atom "TCP-WRITE") conn big 500))
             (cond [(mdl-false? r) r]
                   [(>= i 10) r]
                   [else (sleep 0.01) (loop (add1 i))])))
         (check-true (mdl-false? res))
         (check-equal? (car (mdl-false-payload res)) "WRITE-FAILED")
         (mdl-apply (mdl-atom "TCP-CLOSE") conn)
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l)
         (void))))
    (lambda ()
      (when ci (with-handlers ([exn:fail? void]) (close-input-port ci)))
      (when co (with-handlers ([exn:fail? void]) (close-output-port co)))
      (tcp-bridge-close-all! bridge))))

(test-case "F01/F03: TCP-WRITE rejects non-byte chars (>255) and enforces bounded write deadline"
  (define-values (ctx bridge _out) (make-test-context))
  (define ci #f)
  (define co #f)
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (define p (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))
         (define-values (in out) (tcp-connect "127.0.0.1" p))
         (set! ci in)
         (set! co out)
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))

         (check-exn #rx"byte-range characters"
                    (lambda () (mdl-apply (mdl-atom "TCP-WRITE") conn "A\u0100")))

         (define utf8-bytes (string->bytes/utf-8 "æøå"))
         (define latin1-str (bytes->string/latin-1 utf8-bytes))
         (check-equal? (mdl-apply (mdl-atom "TCP-WRITE") conn latin1-str 1000) (mdl-root-atom "T"))
         (check-equal? (read-exact-bytes-bounded in (bytes-length utf8-bytes) 3) utf8-bytes)

         (define big-chunk (make-string (* 16 1024 1024) #\X))
         (define start-ms (current-inexact-monotonic-milliseconds))
         (define wres (mdl-apply (mdl-atom "TCP-WRITE") conn big-chunk 120))
         (define elapsed-ms (- (current-inexact-monotonic-milliseconds) start-ms))
         (check-true (mdl-false? wres))
         (check-equal? (mdl-false-payload wres) '("WRITE-TIMEOUT"))
         (check-true (< elapsed-ms 2000) (format "write timeout took too long: ~a ms" elapsed-ms))

         (check-equal? (mdl-apply (mdl-atom "TCP-CLOSE") conn) (mdl-root-atom "T"))
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l)
         (void))))
    (lambda ()
      (when ci (with-handlers ([exn:fail? void]) (close-input-port ci)))
      (when co (with-handlers ([exn:fail? void]) (close-output-port co)))
      (tcp-bridge-close-all! bridge))))
