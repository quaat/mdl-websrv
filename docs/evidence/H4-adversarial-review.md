# Evidence — Independent Adversarial Review (Phase II, Gate H4)

- **Date:** 2026-12-01
- **Reviewer:** Independent read-only `research` subagent (`1f23f822-0318-4189-88e0-228db6547bb4`)
- **Reviewed Commit:** `a6e143a` (`mdl-racket` verified untouched at `c75c232cd2d05177ac9605525158b89eb42295c4`, only pre-existing `M mdl/lang/reader.rkt` present)

## Findings & Dispositions (10 Individual Items)

1. **[HIGH] Missing HTTP-layer stalled-reader backpressure integration test (`tests/integration_test.rkt:318-455`)**
   - **Disposition:** Resolved. Added `Integration E: HTTP server recovers from stalled-reader write backpressure timeout` in `tests/integration_test.rkt` using a controlled 8 MiB fixture (since Linux loopback `tcp_wmem`/`tcp_rmem` absorbs 1 MiB without blocking) and 250 ms write deadline via `START-SERVER`, verifying `WRITE-TIMEOUT`, non-blocking `TCP-CLOSE`, subsequent `GET /about.html` `200 OK`, and `0` leaked listeners/connections.
2. **[HIGH] Potential indefinite hang in `wait-for-readiness` error path (`tests/integration_test.rkt:55-58`)**
   - **Disposition:** Resolved. Updated `wait-for-readiness` to call `subprocess-kill` and `sync/timeout` on `proc` *before* draining `err` with a bounded `read-available-bounded` loop.
3. **[MEDIUM] Unbounded `port->string`/`sync`/`read-bytes` in unit and feasibility tests (`tests/tcp_bridge_test.rkt`, `tests/file_feasibility_test.rkt`)**
   - **Disposition:** Resolved. Added `read-all-bytes-bounded`, `read-exact-bytes-bounded`, and `sync/timeout` bounds across all socket and thread operations.
4. **[MEDIUM] Missing `dynamic-wind` cleanup on assertion failure in test cases (`tests/integration_test.rkt`, `tests/tcp_bridge_test.rkt`)**
   - **Disposition:** Resolved. Wrapped `proc`/`out`/`err` in the occupied-port test and client sockets/listeners in `dynamic-wind` cleanup handlers.
5. **[MEDIUM] `README.md`, `AGENTS.md`, `docs/ARCHITECTURE.md` still described Phase I & had `/home/thomas/...` paths**
   - **Disposition:** Scheduled and resolved in Gate H5.
6. **[MEDIUM] `info.rkt` misstated collection/dependency layout (`info.rkt:1-6`)**
   - **Disposition:** Scheduled and resolved in Gate H5.
7. **[MEDIUM] Missing `.github/workflows/ci.yml` and `LICENSE` maintainer action**
   - **Disposition:** Scheduled and addressed in Gate H5 (`LICENSE` left for maintainer approval per F12).
8. **[LOW] `READ-HTTP-REQUEST` conflated `TCP-READ` `"READ-FAILED"` with `"READ-TIMEOUT"` after partial bytes (`src/server.mdl:19-22`)**
   - **Disposition:** Resolved. Updated `READ-HTTP-REQUEST` to check `<AND <G=? <LENGTH .CHUNK> 1> <=? <NTH .CHUNK 1> "TIMEOUT">>` before returning `"READ-TIMEOUT"`, returning `.CHUNK` otherwise so `"READ-FAILED"` closes without attempting a `408` write.
9. **[LOW] Permissive `Host` IPv6 literal / port range & strict ASCII-only header-value policy (`src/http.mdl:158-200`)**
   - **Disposition:** Resolved. Tightened `HTTP-IPV6-LITERAL?` to require `:` and added `HTTP-VALID-PORT?` (`0..65535`); documented strict ASCII-only header-value policy in `docs/ARCHITECTURE.md` and `README.md`.
10. **[INFO] `READ-HTTP-REQUEST` returns `431` when 8192 non-terminated bytes arrive followed by EOF (`src/server.mdl:26-30`)**
    - **Disposition:** Retained and documented (any terminated header containing those 8192 bytes would exceed 8192 bytes; avoids buffering `> 8192` bytes).

## Post-Fix Verification

`make check` exited `0` (`19 tests passed`).
