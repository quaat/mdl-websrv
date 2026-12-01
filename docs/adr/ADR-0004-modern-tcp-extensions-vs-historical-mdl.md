# ADR-0004: Modern TCP Extensions vs. Historical MDL Semantics

## Context

Historical 1970s MDL (and `mdl-racket`) had terminal and file `CHANNEL`s (`OPEN`, `CLOSE`, `READSTRING`, `PRINTSTRING`) but no BSD/TCP socket primitives or non-blocking timeout reads.

## Alternatives

1. Extend `mdl-racket`'s internal `CHANNEL` struct to support TCP sockets. (Requires modifying `mdl-racket`, violating upstream immutability.)
2. Keep historical `CHANNEL` semantics untouched in `mdl-racket` and introduce explicitly named modern host extensions (`TCP-LISTENER`, `TCP-CONN`, `TCP-LISTEN`, `TCP-LISTENER-PORT`, `TCP-ACCEPT`, `TCP-READ`, `TCP-WRITE`, `TCP-CLOSE`, `TCP-CLOSE-LISTENER`) in `mdl-websrv`.

## Decision

Choose Alternative 2. Historical MDL semantics (`UNWIND` only on non-local MDL exits, `\` string escapes treating `\r` as `r`, `;` object comments, `MEMBER` non-empty needles, `NEWTYPE`/`CHTYPE`, `#FALSE` payloads) are preserved without modification. All networking extensions are isolated under `TCP-*` names and explicitly documented as modern host extensions.

## Consequences

- Clear separation between historical MDL behavior and modern networking extensions.
- No silent language changes or syntax additions.
- Explicit resource cleanup (`TCP-CLOSE` / `TCP-CLOSE-LISTENER` in MDL plus custodian cleanup in Racket) rather than relying on `UNWIND` for normal return paths.
