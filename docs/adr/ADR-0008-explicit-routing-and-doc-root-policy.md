# ADR-0008: Explicit Routing and Document-Root Policy

## Context

Phase II transitions `mdl-websrv` from serving a hardcoded `"hello from MDL"` string to serving editable HTML5 documents (`www/index.html`, `www/about.html`) while preventing arbitrary filesystem disclosure, path traversal, and mixing of generic HTTP code with website-specific routes.

## Alternatives

1. Map arbitrary URL paths directly to filesystem paths under `www/` via string concatenation and normalization in Racket. (Violates the MDL-first boundary by moving routing into Racket and widens the attack surface.)
2. Keep an explicit route table in MDL (`src/app.mdl`), mapping only approved paths (`/`, `/index.html`, `/about.html`) to fixed filenames (`index.html`, `about.html`), while `src/host_ext.rkt`'s `FILE-READ-BYTES` independently enforces single-segment safe filenames, `lstat` `S_IFREG` checks, and `1 MiB` bounded reads inside the configured `--doc-root` (defaulting to `../www` relative to `src/main.rkt`).

## Decision

Choose Alternative 2.
- `src/app.mdl` owns `APP-ROUTE-FILE`, `APP-MAX-DOC-BYTES` (`1048576`), `Cache-Control: no-store`, `Content-Type: text/html; charset=utf-8`, `HEAD` handling, and error status selection (`404`, `405`, `500` without path/stack leakage).
- `src/http.mdl` and `src/server.mdl` remain generic HTTP/1.1 infrastructure.
- `src/main.rkt` resolves the default document root relative to its source directory (`define-runtime-path`), not the caller's working directory.
- `www/` is maintained by a trusted local operator; the host boundary defends against HTTP traversal/symlinks/FIFOs/oversized files, not a malicious local administrator performing arbitrary atomic races outside the process.

## Consequences

- Zero arbitrary filesystem traversal or repository metadata disclosure (`.git/`, `src/`).
- Live file edits are reflected on the next request without caching or restarting.
- Website routes are cleanly separated from generic HTTP protocol logic.
