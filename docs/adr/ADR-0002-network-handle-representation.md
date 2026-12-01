# ADR-0002: Representation of Network Handles in MDL

## Context

MDL code needs to hold references to open TCP listeners and accepted TCP connections and pass them across `TCP-*` SUBR calls, with type safety so a listener handle cannot be passed where a connection handle is expected.

## Alternatives

1. Pass raw `FIX` integer IDs directly. (Weak typing: easy to confuse listener IDs and connection IDs.)
2. Define custom MDL `NEWTYPE`s `TCP-LISTENER` and `TCP-CONN` with `PRIMTYPE` `FIX`, mapping integer IDs in a Racket-side table owned by the bridge instance.

## Decision

Choose Alternative 2. During bridge installation into an `mdl-context`, `src/tcp_bridge.rkt` invokes `(mdl-apply (mdl-root-atom "NEWTYPE") (mdl-atom "TCP-LISTENER") (mdl-root-atom "FIX"))` and similarly for `TCP-CONN`, then constructs opaque handles via `mdl-chtype` and extracts the underlying `FIX` ID via `mdl-base` after checking `(eq? (mdl-type val) type-atom)`.

## Consequences

- Uses native MDL `NEWTYPE` / `CHTYPE` semantics (`<TYPE .H>` is `TCP-LISTENER` or `TCP-CONN`; `<PRIMTYPE .H>` is `FIX`).
- Prevents accidental mixing of listener and connection handles and allows clean bridge-level tracking and shutdown cleanup of all open handles.
