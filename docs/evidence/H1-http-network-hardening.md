# Evidence — Gate H1: HTTP and Network Hardening

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`

## Changes Implemented

1. **[src/host_ext.rkt](../../src/host_ext.rkt):** Added generic `CLOCK-MONOTONIC-MS` SUBR (monotonic elapsed milliseconds).
2. **[src/tcp_bridge.rkt](../../src/tcp_bridge.rkt):** Symmetrical Latin-1 byte-string representation (`bytes->string/latin-1` / `string->bytes/latin-1`, rejecting characters `> 255`); bounded `TCP-WRITE` with `timeout-ms` (default `5000 ms`) using `write-bytes-avail*` + `sync/timeout/enable-break` + `tcp-abandon-port` on write timeout.
3. **[src/http.mdl](../../src/http.mdl):** RFC 9110/9112 `HTTP-TCHAR?` / `HTTP-TOKEN?` validation, case-sensitive methods, case-insensitive header normalization, `obs-fold` rejection, `Host` validation (required/single/valid on HTTP/1.1), query-string separation (`PATH` / `QUERY`), strict framing rejection (`Transfer-Encoding` -> `501`, `TE`+`CL` -> `400`, duplicate/invalid `CL` -> `400`, non-zero `CL` -> `413`, `Upgrade` -> `501`), exact `8192`-byte header boundary (`431 Request Header Fields Too Large`), and `HEAD` support (omitting body while preserving `Content-Length`).
4. **[src/server.mdl](../../src/server.mdl):** Absolute `5000 ms` request-header deadline in MDL (`READ-HTTP-REQUEST`) returning `408 Request Timeout` on partial/slow-trickle timeouts, plus MDL `UNWIND` cleanup wrapping `HANDLE-CONNECTION` and `START-SERVER`.
5. **Bounded tests ([tcp_bridge_test.rkt](../../tests/tcp_bridge_test.rkt), [http_unit_test.rkt](../../tests/http_unit_test.rkt), [integration_test.rkt](../../tests/integration_test.rkt)):** Bounded socket reads, `curl --max-time 5`, `8191`/`8192`/`8193` header boundary tests, split `\r\n\r\n`, extra trailing bytes, slow-trickle 5000 ms deadline test, and 16 MiB write backpressure timeout test.

## Command & Output

```bash
make check
```

Exit code: `0`

```text
make[1]: Entering directory '/home/thomas/project/quaat/mdl-websrv'
raco test: (file "tests/tcp_bridge_test.rkt")
raco test: (file "tests/http_unit_test.rkt")
raco test: (file "tests/integration_test.rkt")
13 tests passed
make[1]: Leaving directory '/home/thomas/project/quaat/mdl-websrv'
```

## Gate Result: **PASS**
