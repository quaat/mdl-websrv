# Development Plan — `mdl-websrv`

## Phases and Delivery Gates

1. **Phase 0 — Discovery and feasibility (Gate G0):**
   Inspect `mdl-racket` runtime, `#lang mdl` execution, `mdl-define-subr!`, `NEWTYPE`/`CHTYPE`, string primitives, and loopback TCP support.
2. **Phase 1 — Project foundation (Gate G1):**
   Initialize Git repository, `Makefile`, `AGENTS.md`, `docs/`, ADRs, and verify a standalone `#lang mdl` program (`src/hello_check.mdl`) executes via `mdl-racket`.
3. **Phase 2 — Networking proof of concept (Gate G2):**
   Implement `src/tcp_bridge.rkt` with minimal general-purpose `TCP-*` SUBRs and `TCP-LISTENER`/`TCP-CONN` handles; verify real TCP echo/exchange controlled by MDL (`tests/tcp_bridge_test.rkt`).
4. **Phase 3 — HTTP application (Gate G3):**
   Implement `src/http.mdl`, `src/server.mdl`, and `src/main.rkt`; verify `curl --fail --silent --show-error http://localhost:9890/` returns exact `hello from MDL` across successive requests.
5. **Phase 4 — Robustness and verification (Gate G4):**
   Implement unit (`tests/http_unit_test.rkt`) and integration (`tests/integration_test.rkt`) tests covering all functional requirements; perform independent critical review and resolve findings.
6. **Phase 5 — Documentation and delivery (Gate G5):**
   Finalize `README.md`, `docs/STATUS.md`, evidence records, run `make check`, verify `mdl-racket` is untouched, and perform live HTTP verification on port `9890`.

## Phase II — Hardened File-Backed HTML Server (Gates H0–H5)

7. **H0 — Baseline and reproducibility:**
   Verify baseline `ee767ae` against a clean checkout of `mdl-racket` `c75c232` (F04), record review disposition (`F01`–`F12`), and extend development plan.
8. **H1 — HTTP and network hardening:**
   Implement byte-preserving Latin-1 representation (F01), generic monotonic clock SUBR & 5000 ms absolute request deadline (F02), bounded `TCP-WRITE` with `write-bytes-avail-evt` and `tcp-abandon-port` (F03), RFC 9110/9112 parser & `Host` validation (F05), exact 8192-byte header boundary + `431` (F06), strict framing rejection (F07), MDL `UNWIND` connection cleanup (F08), and bounded test helpers (F09).
9. **H2 — Byte representation and file-access feasibility:**
   Run executable experiments on native MDL `OPEN`/`READSTRING` (allowlist pinning, `!` escaping, ASCII-only), introduce bounded read-only `FILE-READ-BYTES` + `BYTES-UTF8-VALID?` in `src/host_ext.rkt`, and test HTML/UTF-8/LF/CRLF/empty/error cases.
10. **H3 — File-backed HTML application:**
    Separate website routing into `src/app.mdl` (`/`, `/index.html`, `/about.html`, `HEAD`, `Cache-Control: no-store`), remove hardcoded `HTTP-RESPONSE-BODY`, create `www/index.html` and `www/about.html`, verify live updates without restart.
11. **H4 — Adversarial reliability and review:**
    Expand acceptance tests (Sections 8 A–E), perform browser DOM/navigation acceptance (Section 8 F), execute independent adversarial review (Section 6.4), and resolve blocking findings.
12. **H5 — Reproducible delivery:**
    Add `.github/workflows/ci.yml` (F10), remove machine-specific paths and update metadata (F11), document licensing decision for maintainer (F12), update `AGENTS.md`/`README.md`/`docs/`, verify clean upstream checkout, and deliver final report.
