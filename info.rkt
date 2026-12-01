#lang info
;; Package metadata for mdl-websrv.
;; Note: This application is NOT an independently installable Racket package;
;; it consumes the sibling checkout ../mdl-racket via PLTCOLLECTS (see Makefile and README.md).
(define collection 'use-pkg-name)
(define deps '("base"))
(define build-deps '("rackunit-lib"))
(define pkg-desc "File-backed HTML HTTP/1.1 web server written in MDL on top of mdl-racket")
(define version "0.2.0")
