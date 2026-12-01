#lang racket/base

(require rackunit
         racket/file
         racket/path
         racket/port
         racket/tcp
         racket/system
         mdl/runtime/core
         "../src/tcp_bridge.rkt"
         "../src/host_ext.rkt")

(define (make-tmp-dir)
  (define base (or (getenv "TMPDIR") "/tmp"))
  (make-temporary-directory "mdl-files-~a" #:base-dir base))

(define (bytes->hex-string bs)
  (apply string-append
         (for/list ([b (in-bytes bs)])
           (format "~a~a"
                   (number->string (arithmetic-shift b -4) 16)
                   (number->string (bitwise-and b #xf) 16)))))

(test-case "Native MDL OPEN/READSTRING limitations: static allowlist, ! escaping, and ASCII-only"
  (define dir (make-tmp-dir))
  (dynamic-wind
    void
    (lambda ()
      (define sub (build-path dir "www"))
      (make-directory sub)
      (define index-file (build-path sub "index.html"))
      (display-to-file #"<!DOCTYPE html><p>Hi!</p>" index-file #:exists 'replace)
      (define content (file->bytes index-file))
      (define sha (call-with-input-file index-file
                    (lambda (p)
                      (define bs (port->bytes p))
                      ;; Use openssl or sha256? Better: Racket's sha256-bytes!
                      (bytes->hex-string (sha256-bytes bs)))))
      (define entry (mdl-read-only-file "index" "html" "DSK" "www" sha (bytes-length content)))
      (define out (open-output-string))
      (define ctx (make-mdl-context #:output-port out
                                    #:read-only-files (list entry)
                                    #:read-only-reader (lambda (_) content)))
      (call-with-mdl-context
       ctx
       (lambda ()
         ;; 1. Native READSTRING strips '!' from <!DOCTYPE html>
         (define ch (mdl-apply (mdl-root-atom "OPEN") "READ" "index" "html" "DSK" "www"))
         (define buf (mdl-apply (mdl-root-atom "ISTRING") 64))
         (define n (mdl-apply (mdl-root-atom "READSTRING") buf ch))
         (mdl-apply (mdl-root-atom "CLOSE") ch)
         (define read-txt (substring (mdl-string-snapshot 'test buf "str") 0 n))
         (check-equal? read-txt "<DOCTYPE html><p>Hi</p>")

         ;; 2. Native OPEN rejects unpinned/unlisted files (cannot open dynamic/edited files)
         (check-exn #rx"OPEN"
                    (lambda ()
                      (mdl-apply (mdl-root-atom "OPEN") "READ" "about" "html" "DSK" "www")))

         ;; 3. Native READSTRING rejects UTF-8 bytes (> 127)
         (define utf8-bytes (string->bytes/utf-8 "æøå"))
         (define ctx2 (make-mdl-context
                       #:output-port (open-output-string)
                       #:read-only-files
                       (list (mdl-read-only-file "utf8" "html" "DSK" "www"
                                                 (bytes->hex-string (sha256-bytes utf8-bytes))
                                                 (bytes-length utf8-bytes)))
                       #:read-only-reader (lambda (_) utf8-bytes)))
         (call-with-mdl-context
          ctx2
          (lambda ()
            (define ch2 (mdl-apply (mdl-root-atom "OPEN") "READ" "utf8" "html" "DSK" "www"))
            (define buf2 (mdl-apply (mdl-root-atom "ISTRING") 16))
            (check-exn #rx"non-ASCII character"
                       (lambda () (mdl-apply (mdl-root-atom "READSTRING") buf2 ch2)))
            (mdl-apply (mdl-root-atom "CLOSE") ch2)
            (void))))))
    (lambda () (delete-directory/files dir))))

(test-case "FILE-READ-BYTES + BYTES-UTF8-VALID? preserve HTML, UTF-8, LF/CRLF, !, entities, and 0-byte files"
  (define dir (make-tmp-dir))
  (define out (open-output-string))
  (define ctx (make-mdl-context #:output-port out))
  (define bridge (make-tcp-bridge))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (install-tcp-subrs! bridge)
         (install-file-subrs! dir)

         ;; Rich HTML with DOCTYPE, !, entities, UTF-8, LF and CRLF
         (define rich-bytes
           (bytes-append
            #"<!DOCTYPE html>\n<html><body>\r\n"
            #"<h1>Hello! &amp; &lt;tag&gt; &copy;</h1>\n"
            (string->bytes/utf-8 "<p>æ ø å é — 🚀</p>\r\n")
            #"</body></html>\n"))
         (display-to-file rich-bytes (build-path dir "rich.html") #:exists 'replace)

         (define loaded (mdl-apply (mdl-atom "FILE-READ-BYTES") "rich.html" 1048576))
         (check-equal? (mdl-apply (mdl-atom "BYTES-UTF8-VALID?") loaded) (mdl-root-atom "T"))
         (check-equal? (mdl-apply (mdl-root-atom "LENGTH") loaded) (bytes-length rich-bytes))

         ;; Round-trip through TCP-WRITE and verify exact wire bytes
         (define l (mdl-apply (mdl-atom "TCP-LISTEN") "127.0.0.1" 0))
         (define p (mdl-apply (mdl-atom "TCP-LISTENER-PORT") l))
         (define-values (ci co) (tcp-connect "127.0.0.1" p))
         (define conn (mdl-apply (mdl-atom "TCP-ACCEPT") l))
         (check-equal? (mdl-apply (mdl-atom "TCP-WRITE") conn loaded 2000) (mdl-root-atom "T"))
         (mdl-apply (mdl-atom "TCP-CLOSE") conn)
         (mdl-apply (mdl-atom "TCP-CLOSE-LISTENER") l)
         (close-output-port co)
         (check-not-false (sync/timeout 3 ci) "timed out waiting for TCP-WRITE data")
         (define wire (read-bytes (add1 (bytes-length rich-bytes)) ci))
         (close-input-port ci)
         (check-equal? wire rich-bytes)

         ;; 0-byte empty file
         (display-to-file #"" (build-path dir "empty.html") #:exists 'replace)
         (define empty-res (mdl-apply (mdl-atom "FILE-READ-BYTES") "empty.html" 1048576))
         (check-equal? empty-res "")
         (check-equal? (mdl-apply (mdl-atom "BYTES-UTF8-VALID?") empty-res) (mdl-root-atom "T"))
         (void))))
    (lambda ()
      (tcp-bridge-close-all! bridge)
      (delete-directory/files dir))))

(test-case "FILE-READ-BYTES enforces bounds, missing/unreadable files, symlinks, directories, FIFOs, and UTF-8 check"
  (define dir (make-tmp-dir))
  (define outside (make-tmp-dir))
  (define ctx (make-mdl-context #:output-port (open-output-string)))
  (dynamic-wind
    void
    (lambda ()
      (call-with-mdl-context
       ctx
       (lambda ()
         (install-file-subrs! dir)

         ;; Missing file
         (define missing (mdl-apply (mdl-atom "FILE-READ-BYTES") "missing.html" 1024))
         (check-equal? (car (mdl-false-payload missing)) "NOT-FOUND")

         ;; Unsafe names rejected
         (for ([bad (in-list '("" "." ".." "../x" "a/b" "a\\b" ".hidden"))])
           (define r (mdl-apply (mdl-atom "FILE-READ-BYTES") bad 1024))
           (check-equal? (car (mdl-false-payload r)) "FORBIDDEN"))

         ;; Oversized file
         (display-to-file (make-bytes 101 65) (build-path dir "big.html") #:exists 'replace)
         (define big (mdl-apply (mdl-atom "FILE-READ-BYTES") "big.html" 100))
         (check-equal? (car (mdl-false-payload big)) "TOO-LARGE")

         ;; Exact max-bytes boundary passes
         (define exact (mdl-apply (mdl-atom "FILE-READ-BYTES") "big.html" 101))
         (check-equal? (string-length exact) 101)

         ;; Symlink escaping document root rejected
         (display-to-file #"secret" (build-path outside "secret.txt") #:exists 'replace)
         (make-file-or-directory-link (build-path outside "secret.txt") (build-path dir "escape.html"))
         (define sym (mdl-apply (mdl-atom "FILE-READ-BYTES") "escape.html" 1024))
         (check-equal? (car (mdl-false-payload sym)) "FORBIDDEN")

         ;; Directory rejected
         (make-directory (build-path dir "subdir"))
         (define d (mdl-apply (mdl-atom "FILE-READ-BYTES") "subdir" 1024))
         (check-equal? (car (mdl-false-payload d)) "FORBIDDEN")

         ;; FIFO (named pipe) rejected without blocking
         (define fifo-path (build-path dir "pipe.html"))
         (define mkfifo-exe (find-executable-path "mkfifo"))
         (when mkfifo-exe
           (check-true (system* mkfifo-exe (path->string fifo-path)))
           (define fifo-res (mdl-apply (mdl-atom "FILE-READ-BYTES") "pipe.html" 1024))
           (check-equal? (car (mdl-false-payload fifo-res)) "FORBIDDEN"))

         ;; Invalid UTF-8 file detected by BYTES-UTF8-VALID?
         (display-to-file #"\xff\xfe\xfd" (build-path dir "badutf8.html") #:exists 'replace)
         (define bad-bytes (mdl-apply (mdl-atom "FILE-READ-BYTES") "badutf8.html" 1024))
         (check-true (mdl-false? (mdl-apply (mdl-atom "BYTES-UTF8-VALID?") bad-bytes)))
         (void))))
    (lambda ()
      (delete-directory/files dir)
      (delete-directory/files outside))))
