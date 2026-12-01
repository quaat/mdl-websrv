# Evidence — Gate G0: Architecture Feasibility

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4` (pre-existing unstaged edit in `mdl/lang/reader.rkt` untouched)
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **curl:** `curl 8.14.1`
- **make:** `GNU Make 4.4.1`

## Verified Capabilities

1. **External loading via `PLTCOLLECTS`:**
   ```bash
   PLTCOLLECTS="/home/thomas/project/quaat/mdl-racket:" racket -e '(require mdl/loader mdl/runtime/core) (displayln (mdl-atom-pname (mdl-root-atom "T")))'
   ```
   Exit code `0`, output: `T`.

2. **Host SUBR registration and custom `NEWTYPE`/`CHTYPE` handles:**
   ```bash
   PLTCOLLECTS="/home/thomas/project/quaat/mdl-racket:" racket -e '
   (require mdl/runtime/core)
   (define ctx (make-mdl-context #:output-port (current-output-port)))
   (call-with-mdl-context ctx
     (lambda ()
       (mdl-define-subr! (mdl-atom "HOST-PING")
         (lambda (s) (string-append "pong:" (mdl-string-snapshot (quote host-ping) s "str"))))
       (mdl-apply (mdl-root-atom "NEWTYPE") (mdl-atom "TCP-CONN") (mdl-root-atom "FIX"))
       (define h (mdl-chtype 1 (mdl-atom "TCP-CONN")))
       (displayln (list (mdl-atom-pname (mdl-type h))
                        (mdl-atom-pname (mdl-type (mdl-gval (mdl-atom "HOST-PING"))))
                        (mdl-apply (mdl-atom "HOST-PING") "hi")))))'
   ```
   Exit code `0`, output: `(TCP-CONN SUBR pong:hi)`.
   Note: `mdl-define-subr!` must receive `(mdl-atom "NAME")` rather than `(mdl-root-atom "NAME")` because `mdl-root-atom` validates against seeded built-in names.

3. **Loopback TCP availability:**
   ```bash
   racket -e '(require racket/tcp) (define l (tcp-listen 0 4 #t "127.0.0.1")) (define-values (h p _ __) (tcp-addresses l #t)) (tcp-close l) (displayln (list h p))'
   ```
   Exit code `0`, output: `(127.0.0.1 42673)`.

## Gate Result: **PASS**
