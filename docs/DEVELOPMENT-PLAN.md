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
