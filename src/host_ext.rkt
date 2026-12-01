#lang racket/base

;; Generic non-TCP host interoperability extensions for MDL.
;; Provides:
;;   - CLOCK-MONOTONIC-MS: monotonic millisecond clock
;;   - FILE-READ-BYTES: bounded read-only file access confined to a root directory
;;   - BYTES-UTF8-VALID?: UTF-8 validation on Latin-1 byte-strings
;; Contains ZERO HTTP, HTML, MIME, or website routing logic.

(require racket/path
         racket/file
         mdl/runtime/core)

(provide install-clock-subrs!
         install-file-subrs!)

(define (install-clock-subrs!)
  (define origin-ms (current-inexact-monotonic-milliseconds))

  ;; (CLOCK-MONOTONIC-MS) -> non-negative FIX milliseconds elapsed since host init
  (mdl-define-subr!
   (mdl-atom "CLOCK-MONOTONIC-MS")
   (lambda ()
     (define elapsed (inexact->exact (floor (- (current-inexact-monotonic-milliseconds) origin-ms))))
     (if (< elapsed 0) 0 elapsed)))

  (void))

(define (safe-relative-filename? name)
  (and (> (string-length name) 0)
       (not (string=? name "."))
       (not (string=? name ".."))
       (not (regexp-match? #px"[/\\\\\x00]" name))
       (not (eqv? (string-ref name 0) #\.))))

(define (regular-non-symlink-stat path)
  ;; #t = lstat (do not follow symlinks). S_IFMT = #o170000, S_IFREG = #o100000.
  (define st (file-or-directory-stat path #t))
  (define mode (hash-ref st 'mode 0))
  (values (= (bitwise-and mode #o170000) #o100000)
          (= (bitwise-and mode #o170000) #o120000)
          (hash-ref st 'size 0)))

(define (install-file-subrs! doc-root)
  (define root-dir (simplify-path (path->complete-path doc-root)))

  ;; (FILE-READ-BYTES rel-name max-bytes)
  ;;   -> Latin-1 byte-STRING on success
  ;;   -> #FALSE ("FORBIDDEN" | "NOT-FOUND" | "TOO-LARGE" | "READ-ERROR" msg)
  (mdl-define-subr!
   (mdl-atom "FILE-READ-BYTES")
   (lambda (rel-name max-bytes)
     (define name-str
       (mdl-string-snapshot 'FILE-READ-BYTES rel-name
                            "FILE-READ-BYTES expects a STRING filename"))
     (unless (and (exact-integer? max-bytes) (>= max-bytes 0))
       (error 'FILE-READ-BYTES "FILE-READ-BYTES expects a non-negative FIX max-bytes"))
     (cond
       [(not (safe-relative-filename? name-str))
        (mdl-false (list "FORBIDDEN" "unsafe filename"))]
       [else
        (define target (build-path root-dir name-str))
        (with-handlers ([exn:fail:filesystem?
                         (lambda (e)
                           (if (not (or (file-exists? target)
                                        (directory-exists? target)
                                        (link-exists? target)))
                               (mdl-false (list "NOT-FOUND" (exn-message e)))
                               (mdl-false (list "READ-ERROR" (exn-message e)))))]
                        [exn:fail?
                         (lambda (e)
                           (mdl-false (list "READ-ERROR" (exn-message e))))])
          (cond
            [(not (or (file-exists? target)
                      (directory-exists? target)
                      (link-exists? target)))
             (mdl-false (list "NOT-FOUND" "file not found"))]
            [else
             (define-values (is-reg? is-link? st-size) (regular-non-symlink-stat target))
             (cond
               [is-link?
                (mdl-false (list "FORBIDDEN" "symbolic link rejected"))]
               [(not is-reg?)
                (mdl-false (list "FORBIDDEN" "not a regular file"))]
               [(> st-size max-bytes)
                (mdl-false (list "TOO-LARGE" "file exceeds max-bytes"))]
               [else
                (call-with-input-file*
                 target
                 (lambda (in)
                   (unless (equal? (port-file-identity in)
                                   (file-or-directory-identity target #t))
                     (error 'FILE-READ-BYTES "file identity changed during open"))
                   (define raw (read-bytes (add1 max-bytes) in))
                   (define bs (if (eof-object? raw) #"" raw))
                   (cond
                     [(> (bytes-length bs) max-bytes)
                      (mdl-false (list "TOO-LARGE" "file grew past max-bytes"))]
                     [else
                      (bytes->string/latin-1 bs)])))])]))])))

  ;; (BYTES-UTF8-VALID? byte-str) -> T | #FALSE ()
  (mdl-define-subr!
   (mdl-atom "BYTES-UTF8-VALID?")
   (lambda (byte-str)
     (define s (mdl-string-snapshot 'BYTES-UTF8-VALID? byte-str
                                    "BYTES-UTF8-VALID? expects a STRING"))
     (for ([ch (in-string s)])
       (when (> (char->integer ch) 255)
         (error 'BYTES-UTF8-VALID? "expected byte-range characters (0..255)")))
     (define bs (string->bytes/latin-1 s))
     (with-handlers ([exn:fail:contract? (lambda (_) (mdl-false '()))])
       (bytes->string/utf-8 bs)
       (mdl-root-atom "T"))))

  (void))
