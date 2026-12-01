# ADR-0001: MDL/Racket Interoperability Boundary

## Context

`mdl-racket` implements historical MDL primitives (`PRINC`, `READSTRING`, `OPEN`, `CLOSE`, etc.) but provides no TCP socket operations. We need to expose networking to MDL without turning the project into a Racket HTTP server or modifying `mdl-racket`.

## Alternatives

1. Implement the HTTP server in Racket and call an MDL function only to obtain `"hello from MDL"`. (Rejected: violates MDL-first architectural principle.)
2. Modify `mdl-racket`'s `core.rkt` `builtin-table` to add TCP primitives. (Rejected: violates the rule treating `mdl-racket` as an unmodified upstream dependency.)
3. Register minimal, general-purpose TCP host SUBRs in an `mdl-context` using `mdl-racket`'s exported `mdl-define-subr!` API inside `mdl-websrv`.

## Decision

Choose Alternative 3. `src/tcp_bridge.rkt` registers seven general-purpose TCP SUBRs (`TCP-LISTEN`, `TCP-LISTENER-PORT`, `TCP-ACCEPT`, `TCP-READ`, `TCP-WRITE`, `TCP-CLOSE`, `TCP-CLOSE-LISTENER`) in an `mdl-context` via `(mdl-define-subr! (mdl-atom ...) ...)`. Zero HTTP logic resides in Racket.

## Consequences

- `mdl-racket` remains untouched.
- All HTTP parsing, dispatch, response construction, and server loop control live in MDL (`src/http.mdl`, `src/server.mdl`).
- `TCP-READ` uses `bytes->string/latin-1` (1-to-1 byte/char mapping) so malformed non-UTF-8 bytes reach MDL cleanly instead of crashing in Racket.
