# Evidence — Independent Critical Review (Phase 4)

- **Date:** 2026-12-01
- **Reviewer:** Independent read-only `research` subagent (`d8c3bb3b-25c5-49a0-bb5b-53be172d1c46`)
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4` (only pre-existing unstaged edit in `mdl/lang/reader.rkt` present)

## Review Summary Across 8 Dimensions

- **CRITICAL findings:** 0
- **HIGH findings:** 0
- **MEDIUM findings:** 2
- **LOW / INFO findings:** 6 low, 6 info

## Findings & Resolutions

1. **[MEDIUM] `START-SERVER` silently returned `T` (exit `0`) when `TCP-ACCEPT` failed (`src/server.mdl:62-63`)**
   - **Resolution:** Updated `START-SERVER` to log `"Accept failed"` with the `#FALSE` reason payload, close the listener, and return `%<>` so `src/main.rkt` exits with code `1`. Also removed unused `"OPT" (MAX-REQUESTS 0)`.
2. **[MEDIUM] `tests/tcp_bridge_test.rkt` hardcoded `/tmp/` instead of honoring `TMPDIR` (`tests/tcp_bridge_test.rkt:20`)**
   - **Resolution:** Updated to `(make-temporary-file "mdl-echo-~a.mdl" #f (or (getenv "TMPDIR") "/tmp"))`.
3. **[LOW] `Content-Length` uses MDL `<LENGTH .BODY>` (char count) while `TCP-WRITE` encodes UTF-8 (`src/http.mdl:14`)**
   - **Status:** Documented as known limitation for non-ASCII response bodies; all current server bodies are pure ASCII (`14`, `11`, `18`, `9` bytes).
4. **[LOW] Per-read timeout resets on each `TCP-READ` chunk (`src/server.mdl:5-22`)**
   - **Status:** Accepted for minimal sequential PoC (documented in `docs/ARCHITECTURE.md` / `README.md`).
5. **[LOW] `READ-HTTP-REQUEST` checked `MAX-BYTES` before `HTTP-HEADER-END` (`src/server.mdl:19-22`)**
   - **Resolution:** Updated `READ-HTTP-REQUEST` to check `<MEMBER ,HTTP-HEADER-END .BUF>` first and enforce `MAX-BYTES` on the header block length (or incomplete buffer length).
6. **[LOW] Formal parameter `T` in `HTTP-VALID-TARGET?` shadowed MDL atom `T` (`src/http.mdl:29-37`)**
   - **Resolution:** Renamed formal parameter `T` to `TARGET`.
7. **[LOW] Missing idle 0-byte timeout integration test, `curl-exe` guard, and extra unit cases**
   - **Resolution:** Added silent 0-byte timeout test and `curl-exe` check in `tests/integration_test.rkt`, plus empty header value, HTAB header value, trailing body bytes, and `POST /unknown` unit tests in `tests/http_unit_test.rkt`.
8. **[INFO] `make check` discarded `hello_check.mdl` stdout (`Makefile:27`)**
   - **Resolution:** Updated `make check` to assert `$(RACKET) src/hello_check.mdl | grep -qx "hello from MDL"`.

## Post-Fix Verification

`make check` exited `0` (`12 tests passed`).
