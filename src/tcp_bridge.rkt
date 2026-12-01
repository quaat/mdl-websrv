#lang racket/base

;; Minimal general-purpose TCP socket interoperability layer for MDL.
;; Uses symmetrical 1-to-1 Latin-1 byte-string encoding on TCP-READ / TCP-WRITE.
;; Contains ZERO HTTP logic: no parsing, no routing, no headers, no response strings.

(require racket/tcp
         racket/path
         mdl/runtime/core
         (only-in mdl/lang/main))

(provide make-tcp-bridge
         tcp-bridge?
         install-tcp-subrs!
         tcp-bridge-close-all!
         tcp-bridge-stats
         load-mdl-file!)

(define-namespace-anchor bridge-anchor)

(struct tcp-bridge
  (listeners connections [next-id #:mutable])
  #:transparent)

(struct tcp-conn-entry (in out [abandoned? #:mutable]) #:transparent)

(define (make-tcp-bridge)
  (tcp-bridge (make-hasheqv) (make-hasheqv) 1))

(define (alloc-id! bridge)
  (define id (tcp-bridge-next-id bridge))
  (set-tcp-bridge-next-id! bridge (add1 id))
  id)

(define (tcp-bridge-stats bridge)
  (values (hash-count (tcp-bridge-listeners bridge))
          (hash-count (tcp-bridge-connections bridge))))

(define (safe-close-listener! l)
  (with-handlers ([exn:fail? void])
    (tcp-close l)))

(define (safe-abandon-or-close-in! in abandoned?)
  (with-handlers ([exn:fail? void])
    (if (and abandoned? (tcp-port? in))
        (tcp-abandon-port in)
        (close-input-port in))))

(define (safe-abandon-or-close-out! out abandoned?)
  (with-handlers ([exn:fail? void])
    (if (and abandoned? (tcp-port? out))
        (tcp-abandon-port out)
        (close-output-port out))))

(define (safe-close-conn! entry)
  (define abandoned? (tcp-conn-entry-abandoned? entry))
  (safe-abandon-or-close-in! (tcp-conn-entry-in entry) abandoned?)
  (safe-abandon-or-close-out! (tcp-conn-entry-out entry) abandoned?))

(define (tcp-bridge-close-all! bridge)
  (for ([entry (in-list (hash-values (tcp-bridge-connections bridge)))])
    (safe-close-conn! entry))
  (hash-clear! (tcp-bridge-connections bridge))
  (for ([l (in-list (hash-values (tcp-bridge-listeners bridge)))])
    (safe-close-listener! l))
  (hash-clear! (tcp-bridge-listeners bridge))
  (void))

(define (check-handle-id who val expected-type-atom)
  (unless (eq? (mdl-type val) expected-type-atom)
    (error who "expected ~a handle, got ~a"
           (mdl-atom-pname expected-type-atom)
           (mdl-atom-pname (mdl-type val))))
  (define base (mdl-base val))
  (if (mdl-word? base)
      (mdl-word-bits base)
      base))

(define (byte-string->bytes who s)
  (for ([ch (in-string s)])
    (when (> (char->integer ch) 255)
      (error who "TCP-WRITE requires byte-range characters (0..255), got code ~a"
             (char->integer ch))))
  (string->bytes/latin-1 s))

(define (install-tcp-subrs! bridge)
  (define listener-type-atom (mdl-atom "TCP-LISTENER"))
  (define conn-type-atom (mdl-atom "TCP-CONN"))
  (define fix-atom (mdl-root-atom "FIX"))
  (define t-atom (mdl-root-atom "T"))

  ;; Register modern opaque handle types using native MDL NEWTYPE over FIX.
  ;; Note: typed integer handles are a programmer type-safety discipline, not a security sandbox.
  (mdl-apply (mdl-root-atom "NEWTYPE") listener-type-atom fix-atom)
  (mdl-apply (mdl-root-atom "NEWTYPE") conn-type-atom fix-atom)

  (define (get-live-listener who val)
    (define id (check-handle-id who val listener-type-atom))
    (or (hash-ref (tcp-bridge-listeners bridge) id #f)
        (error who "closed TCP-LISTENER handle ~a" id)))

  (define (get-live-conn who val)
    (define id (check-handle-id who val conn-type-atom))
    (or (hash-ref (tcp-bridge-connections bridge) id #f)
        (error who "closed TCP-CONN handle ~a" id)))

  ;; (TCP-LISTEN host port) -> TCP-LISTENER | #FALSE ("LISTEN-FAILED" msg)
  (mdl-define-subr!
   (mdl-atom "TCP-LISTEN")
   (lambda (host port)
     (define host-str (mdl-string-snapshot 'TCP-LISTEN host "TCP-LISTEN expects a STRING host"))
     (unless (and (exact-integer? port) (<= 0 port 65535))
       (error 'TCP-LISTEN "TCP-LISTEN expects a FIX port in 0..65535"))
     (with-handlers ([exn:fail?
                      (lambda (e)
                        (mdl-false (list "LISTEN-FAILED" (exn-message e))))])
       (define listener (tcp-listen port 16 #t host-str))
       (define id (alloc-id! bridge))
       (hash-set! (tcp-bridge-listeners bridge) id listener)
       (mdl-chtype id listener-type-atom))))

  ;; (TCP-LISTENER-PORT listener) -> FIX
  (mdl-define-subr!
   (mdl-atom "TCP-LISTENER-PORT")
   (lambda (listener-handle)
     (define listener (get-live-listener 'TCP-LISTENER-PORT listener-handle))
     (define-values (_local-host local-port _remote-host _remote-port)
       (tcp-addresses listener #t))
     local-port))

  ;; (TCP-ACCEPT listener) -> TCP-CONN | #FALSE ("ACCEPT-FAILED" msg)
  (mdl-define-subr!
   (mdl-atom "TCP-ACCEPT")
   (lambda (listener-handle)
     (define listener (get-live-listener 'TCP-ACCEPT listener-handle))
     (with-handlers ([exn:fail?
                      (lambda (e)
                        (mdl-false (list "ACCEPT-FAILED" (exn-message e))))])
       (define-values (in out) (tcp-accept/enable-break listener))
       (define id (alloc-id! bridge))
       (hash-set! (tcp-bridge-connections bridge) id (tcp-conn-entry in out #f))
       (mdl-chtype id conn-type-atom))))

  ;; (TCP-READ conn max-bytes timeout-ms) -> byte-STRING | #FALSE ("TIMEOUT" | "READ-FAILED" msg)
  ;; Uses 1-to-1 Latin-1 byte-to-char mapping so raw wire bytes reach MDL losslessly.
  (mdl-define-subr!
   (mdl-atom "TCP-READ")
   (lambda (conn-handle max-bytes timeout-ms)
     (define entry (get-live-conn 'TCP-READ conn-handle))
     (unless (and (exact-integer? max-bytes) (> max-bytes 0))
       (error 'TCP-READ "TCP-READ expects a positive FIX max-bytes"))
     (unless (and (exact-integer? timeout-ms) (>= timeout-ms 0))
       (error 'TCP-READ "TCP-READ expects a non-negative FIX timeout-ms"))
     (define in (tcp-conn-entry-in entry))
     (with-handlers ([exn:fail?
                      (lambda (e)
                        (mdl-false (list "READ-FAILED" (exn-message e))))])
       (define ready (sync/timeout/enable-break (/ timeout-ms 1000.0) in))
       (cond
         [(not ready) (mdl-false (list "TIMEOUT"))]
         [else
          (define buf (make-bytes max-bytes))
          (define n (read-bytes-avail! buf in))
          (cond
            [(eof-object? n) ""]
            [else (bytes->string/latin-1 (subbytes buf 0 n))])]))))

  ;; (TCP-WRITE conn byte-str [timeout-ms]) -> T | #FALSE ("WRITE-TIMEOUT" | "WRITE-FAILED" msg)
  ;; Uses an absolute monotonic write deadline and write-bytes-avail-evt for partial writes.
  ;; On timeout, abandons the TCP port so subsequent TCP-CLOSE will not block flushing.
  (mdl-define-subr!
   (mdl-atom "TCP-WRITE")
   (lambda (conn-handle data [timeout-ms 5000])
     (define entry (get-live-conn 'TCP-WRITE conn-handle))
     (define data-str (mdl-string-snapshot 'TCP-WRITE data "TCP-WRITE expects a STRING"))
     (unless (and (exact-integer? timeout-ms) (>= timeout-ms 0))
       (error 'TCP-WRITE "TCP-WRITE expects a non-negative FIX timeout-ms"))
     (define bs (byte-string->bytes 'TCP-WRITE data-str))
     (define out (tcp-conn-entry-out entry))
     (define total (bytes-length bs))
     (define deadline (+ (current-inexact-monotonic-milliseconds) timeout-ms))
     (with-handlers ([exn:fail?
                      (lambda (e)
                        (mdl-false (list "WRITE-FAILED" (exn-message e))))])
       (let loop ([offset 0])
         (cond
           [(>= offset total) t-atom]
           [else
            (define rem-ms (- deadline (current-inexact-monotonic-milliseconds)))
            (cond
              [(<= rem-ms 0)
               (set-tcp-conn-entry-abandoned?! entry #t)
               (safe-abandon-or-close-out! out #t)
               (mdl-false (list "WRITE-TIMEOUT"))]
              [else
               (define ready (sync/timeout/enable-break (/ rem-ms 1000.0) out))
               (cond
                 [(not ready)
                  (set-tcp-conn-entry-abandoned?! entry #t)
                  (safe-abandon-or-close-out! out #t)
                  (mdl-false (list "WRITE-TIMEOUT"))]
                 [else
                  (define n (write-bytes-avail* bs out offset total))
                  (loop (+ offset (or n 0)))])])])))))

  ;; (TCP-CLOSE conn) -> T (idempotent)
  (mdl-define-subr!
   (mdl-atom "TCP-CLOSE")
   (lambda (conn-handle)
     (define id (check-handle-id 'TCP-CLOSE conn-handle conn-type-atom))
     (define entry (hash-ref (tcp-bridge-connections bridge) id #f))
     (when entry
       (hash-remove! (tcp-bridge-connections bridge) id)
       (safe-close-conn! entry))
     t-atom))

  ;; (TCP-CLOSE-LISTENER listener) -> T (idempotent)
  (mdl-define-subr!
   (mdl-atom "TCP-CLOSE-LISTENER")
   (lambda (listener-handle)
     (define id (check-handle-id 'TCP-CLOSE-LISTENER listener-handle listener-type-atom))
     (define listener (hash-ref (tcp-bridge-listeners bridge) id #f))
     (when listener
       (hash-remove! (tcp-bridge-listeners bridge) id)
       (safe-close-listener! listener))
     t-atom))

  (void))

;; Load a `#lang mdl` file into the currently active `mdl-context`.
(define (load-mdl-file! path)
  (define ns (make-base-empty-namespace))
  (define anchor-ns (namespace-anchor->namespace bridge-anchor))
  (namespace-attach-module anchor-ns 'mdl/runtime/core ns)
  (namespace-attach-module anchor-ns 'mdl/lang/main ns)
  (parameterize ([current-namespace ns])
    (dynamic-require (path->complete-path path) #f)))
