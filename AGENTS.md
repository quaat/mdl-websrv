# Agent Instructions — `mdl-websrv`

## Purpose and Scope

`mdl-websrv` is a minimal, functional HTTP/1.1 web server written primarily in the MDL programming language running on the `mdl-racket` implementation. It listens on `127.0.0.1:9890` by default and responds to `GET /` with the exact body `hello from MDL`.

This is a proof of concept demonstrating MDL as a network-connected application language. Non-goals include TLS, authentication, databases, templating, concurrency/worker pools, WebSockets, or full HTTP/1.1 compliance.

## Architectural Constraints & MDL-First Policy

1. **MDL-first implementation:** Application entry logic (`START-SERVER`), server accept loop, connection handling, bounded request reading, HTTP request parsing and validation, method/path dispatch, HTTP response construction (including CRLF termination and dynamic `Content-Length`), and application payload (`"hello from MDL"`) MUST reside in MDL (`src/http.mdl`, `src/server.mdl`).
2. **Minimal Racket interop:** Racket (`src/tcp_bridge.rkt`, `src/main.rkt`) MUST be limited to OS/TCP socket primitives (`TCP-LISTEN`, `TCP-LISTENER-PORT`, `TCP-ACCEPT`, `TCP-READ`, `TCP-WRITE`, `TCP-CLOSE`, `TCP-CLOSE-LISTENER`), namespace loading of `.mdl` files, CLI argument parsing, and signal/custodian cleanup.
3. **No HTTP in Racket:** Never place HTTP parsing, routing, status selection, header construction, or `"hello from MDL"` inside Racket code.
4. **Historical MDL fidelity:** Preserve `mdl-racket` syntax, types, control structures, and semantics. Do not invent new MDL syntax. Clearly distinguish modern TCP host SUBRs/NEWTYPEs (`TCP-LISTENER`, `TCP-CONN`, `TCP-*`) from historical MDL built-ins.

## Upstream Dependency Rules (`mdl-racket`)

- Treat `../mdl-racket` as a read-only upstream dependency.
- **Do not modify** any file under `../mdl-racket` (including pre-existing uncommitted changes).
- Consume `mdl-racket` via `PLTCOLLECTS` (`MDL_RACKET_DIR ?= ../mdl-racket`), without requiring global `raco pkg install`.
- If a defect or missing capability in `mdl-racket` blocks work, document a minimal reproducible example and proposed resolution rather than silently working around it in Racket.

## Build, Run, and Test Commands

```bash
make setup   # Verify toolchain and compile Racket modules
make run     # Run the HTTP server on 127.0.0.1:9890 (foreground)
make test    # Run unit and integration tests via raco test
make check   # Run setup, standalone #lang mdl check, and full test suite
make clean   # Remove compiled/ artifacts
```

Direct Racket execution (without `make`):

```bash
PLTCOLLECTS="/home/thomas/project/quaat/mdl-racket:" racket src/main.rkt
```

## Testing Requirements & Definition of Done

- All unit tests (`tests/http_unit_test.rkt`, `tests/tcp_bridge_test.rkt`) and integration tests (`tests/integration_test.rkt`) must pass via `make test` and `make check`.
- Integration tests must launch the real `src/main.rkt` process, wait deterministically on the stdout readiness line, and test both an isolated ephemeral port and default port `9890` (failing explicitly if `9890` is already occupied).
- Every gate (G0–G5) must have recorded evidence under `docs/evidence/`.
- Do not weaken tests, suppress failures, or fake passing checks.

## Reporting Evidence and Uncertainties

- Only report commands, file paths, symbol names, commit SHAs, and test outputs directly observed in this session.
- Record the tested `mdl-racket` Git SHA, Racket version, and OS environment in `docs/STATUS.md` and evidence files.
- Keep `docs/STATUS.md` updated as the handover record for subsequent AI sessions.
