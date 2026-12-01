# Evidence — Gate H3: File-Backed HTML Application

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **curl:** `curl 8.14.1`

## Implementation

- [src/app.mdl](../../src/app.mdl): Explicit MDL route table (`/` -> `index.html`, `/index.html` -> `index.html`, `/about.html` -> `about.html`), `APP-MAX-DOC-BYTES = 1048576`, per-request `FILE-READ-BYTES` + `BYTES-UTF8-VALID?`, `Cache-Control: no-store`, `HEAD` support across success and error responses, and safe `404`/`405`/`500` responses without path leakage.
- [src/server.mdl](../../src/server.mdl): Hardcoded fallback removed; all parsed requests delegate to `APP-HANDLE-REQUEST`.
- [src/main.rkt](../../src/main.rkt): Resolves default document root relative to source (`../www`), supports `--doc-root`, installs `FILE-READ-BYTES` / `BYTES-UTF8-VALID?` / `CLOCK-MONOTONIC-MS` / `TCP-*`.
- [www/index.html](../../www/index.html) & [www/about.html](../../www/about.html): Valid HTML5 pages with H1 `Hello from MDL`, H2, internal/external/fragment links, entities, and UTF-8 content.

## Verification

1. `make check` exited `0` (`18 tests passed`), including byte-identical verification of `/`, `/index.html`, `/index.html?v=2`, `/about.html`, `HEAD`, live file updates without restart, and file isolation tests.
2. Live `curl` + `cmp` on port `9890`:
   - `curl --max-time 5 --fail --silent --show-error http://localhost:9890/ --output /tmp/mdl-index-response.html` (`#t`)
   - `cmp www/index.html /tmp/mdl-index-response.html` (`#t`, byte-identical)
   - `curl --max-time 5 -i --silent --show-error http://localhost:9890/about.html` (`HTTP/1.1 200 OK`, `Content-Type: text/html; charset=utf-8`, `Content-Length: 1392`, `Cache-Control: no-store`)
   - Clean `SIGINT` exit `0`.

## Gate Result: **PASS**
