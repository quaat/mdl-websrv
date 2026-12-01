#lang racket/base

;; Generic non-TCP host interoperability extensions for MDL.
;; Provides monotonic millisecond timing (and in H2 bounded read-only file access).
;; Contains ZERO HTTP, HTML, MIME, or website routing logic.

(require mdl/runtime/core)

(provide install-clock-subrs!)

(define (install-clock-subrs!)
  (define origin-ms (current-inexact-monotonic-milliseconds))

  ;; (CLOCK-MONOTONIC-MS) -> non-negative FIX milliseconds elapsed since host init
  (mdl-define-subr!
   (mdl-atom "CLOCK-MONOTONIC-MS")
   (lambda ()
     (define elapsed (inexact->exact (floor (- (current-inexact-monotonic-milliseconds) origin-ms))))
     (if (< elapsed 0) 0 elapsed)))

  (void))
