# Agent Instructions — `mdl-websrv`

## Purpose and Scope

`mdl-websrv` is a small, reliable, file-backed HTTP/1.1 HTML web server written primarily in the MDL programming language running on `mdl-racket`. It listens on `127.0.0.1:9890` by default and serves editable HTML5 pages from `www/` (`/` -> `www/index.html`, `/index.html` -> `www/index.html`, `/about.html` -> `www/about.html`) without restarting.

Non-goals include TLS, authentication, databases, templating engines, worker pools/async frameworks, WebSockets, or unrestricted filesystem hosting. (The Phase I `"hello from MDL"` check remains preserved only as `src/hello_check.mdl`.)

## Architectural Constraints & MDL-First Policy

1. **MDL-first implementation:** Application entry (`START-SERVER`), accept loop, connection handling, bounded request reading, monotonic deadline policy (`5000 ms` request-header deadline, `2000 ms` idle read timeout), RFC 9110/9112 HTTP parsing and framing validation, explicit routing (`APP-ROUTE-FILE`, `APP-HANDLE-REQUEST`), MIME/status selection, byte `Content-Length` calculation, HTTP response serialization, and recoverable error handling MUST reside in MDL (`src/http.mdl`, `src/app.mdl`, `src/server.mdl`).
2. **Never migrate MDL code to Racket:** Future agents MUST NOT move working MDL logic into Racket for convenience.
3. **Minimal Racket interop:** Racket (`src/tcp_bridge.rkt`, `src/host_ext.rkt`, `src/main.rkt`) MUST be limited to OS/TCP primitives (`TCP-LISTEN`, `TCP-LISTENER-PORT`, `TCP-ACCEPT`, `TCP-READ`, `TCP-WRITE`, `TCP-CLOSE`, `TCP-CLOSE-LISTENER`), monotonic elapsed time (`CLOCK-MONOTONIC-MS`), bounded regular-file byte reading (`FILE-READ-BYTES`), byte UTF-8 validation (`BYTES-UTF8-VALID?`), `.mdl` namespace loading, CLI parsing, and custodian/signal cleanup.
4. **No HTTP or website logic in Racket:** Never place HTTP parsing, routing, MIME selection, HTML interpretation, status selection, or website paths inside Racket code.
5. **Historical MDL fidelity:** Preserve `mdl-racket` syntax, types, control structures, and semantics. Do not invent new MDL syntax. Clearly isolate and document modern host extensions (`TCP-*`, `CLOCK-MONOTONIC-MS`, `FILE-READ-BYTES`, `BYTES-UTF8-VALID?`).

## Upstream Dependency Rules (`mdl-racket`)

- Treat `../mdl-racket` as a read-only upstream dependency.
- **Do not modify** any file under `../mdl-racket` (including pre-existing uncommitted changes).
- Consume `mdl-racket` via `PLTCOLLECTS` (`MDL_RACKET_DIR ?= ../mdl-racket`), without requiring global `raco pkg install`.
- If a defect or missing capability in `mdl-racket` blocks work, document a minimal reproducible example and proposed resolution rather than silently working around it in Racket.

## Build, Run, and Test Commands

```bash
make setup   # Verify toolchain (racket, curl, mdl-racket) and compile Racket modules
make run     # Run the HTTP server on 127.0.0.1:9890 (foreground)
make test    # Run unit, feasibility, and integration tests via raco test
make check   # Run setup, standalone #lang mdl smoke check, and full test suite
make clean   # Remove compiled/ artifacts
```

Portable direct Racket execution (from `mdl-websrv/`):

```bash
PLTCOLLECTS="$(cd ../mdl-racket && pwd):" racket src/main.rkt
```

## Testing Requirements & Definition of Done

- All test suites (`tests/tcp_bridge_test.rkt`, `tests/http_unit_test.rkt`, `tests/file_feasibility_test.rkt`, `tests/integration_test.rkt`) must pass via `make test` and `make check`.
- All socket, thread, `curl`, and subprocess operations in tests must use explicit finite bounds.
- Integration tests must launch the real `src/main.rkt` process, wait deterministically on the stdout readiness line, and verify both ephemeral ports and default port `9890` (failing explicitly if `9890` is occupied).
- Every gate (`G0`–`G5`, `H0`–`H5`) must have recorded evidence under `docs/evidence/`.
- Do not weaken tests, suppress failures, or fake passing checks.

## Reporting Evidence and Uncertainties

- Only report commands, file paths, symbol names, commit SHAs, and test outputs directly observed in this session.
- Record the tested `mdl-racket` Git SHA, clean-checkout status, Racket version, and OS environment in `docs/STATUS.md` and evidence files.
- Keep `docs/STATUS.md` updated as the handover record for subsequent AI sessions.
