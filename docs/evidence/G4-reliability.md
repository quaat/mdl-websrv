# Evidence — Gate G4: Application Reliability

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **curl:** `curl 8.14.1`

## Test Suites

- [tcp_bridge_test.rkt](../../tests/tcp_bridge_test.rkt) (5 test cases): MDL-controlled echo over TCP, occupied port failure, timeout/EOF/non-UTF-8 reads, closed-peer write failure, handle type safety & zero leaked sockets.
- [http_unit_test.rkt](../../tests/http_unit_test.rkt) (4 test cases): `HTTP-BUILD-RESPONSE` CRLF & `Content-Length`, `HTTP-PARSE-REQUEST` valid/invalid/edge cases, `HTTP-DISPATCH` (`200`, `404`, `405` + `Allow: GET`, `400`).
- [integration_test.rkt](../../tests/integration_test.rkt) (3 test cases):
  - Ephemeral port (`--port 0` parsed from stdout readiness line): `GET /` (HTTP/1.1 & HTTP/1.0), `GET /unknown` (`404`), `POST /` (`405` + `Allow: GET`), malformed & non-UTF-8 (`400`), oversized > 8192 bytes (`400`), immediate 0-byte disconnect, partial EOF (`400`), partial timeout (`400`), silent 0-byte timeout (clean close), 5 successive `GET /` requests, `SIGINT` exit `0` + immediate port re-bind.
  - Occupied port startup failure (non-zero exit + `"Failed to bind"`).
  - Default port `9890` free-port check + `curl --fail --silent --show-error http://localhost:9890/` (x2, exact 14 bytes `hello from MDL`) + raw header verification + `SIGINT` exit `0` + port release.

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
12 tests passed
make[1]: Leaving directory '/home/thomas/project/quaat/mdl-websrv'
```

## Independent Review

See [G4-independent-review.md](G4-independent-review.md) — 0 CRITICAL, 0 HIGH findings; MEDIUM and LOW items addressed and re-verified.

## Gate Result: **PASS**
