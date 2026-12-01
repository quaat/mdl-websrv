# Evidence — Gate H4: Adversarial Reliability, Acceptance Tests, and Browser Verification

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **curl:** `curl 8.14.1`

## Automated Acceptance Suite (`make check`)

```bash
make check
```

Exit code: `0`

```text
make[1]: Entering directory '/home/thomas/project/quaat/mdl-websrv'
raco test: (file "tests/tcp_bridge_test.rkt")
raco test: (file "tests/http_unit_test.rkt")
raco test: (file "tests/file_feasibility_test.rkt")
raco test: (file "tests/integration_test.rkt")
19 tests passed
make[1]: Leaving directory '/home/thomas/project/quaat/mdl-websrv'
```

Coverage across Sections 8 A–E:
- `tests/tcp_bridge_test.rkt` (6 tests): TCP echo, occupied port, timeout/EOF/non-UTF-8, type safety, closed-peer write, non-byte char rejection & 16 MiB `WRITE-TIMEOUT` + `tcp-abandon-port` close.
- `tests/http_unit_test.rkt` (5 tests): byte `Content-Length`, `HEAD`, RFC 9110 tokens, case-insensitive headers, query splitting, Host/obs-fold/framing validation, `8191`/`8192`/`8193` limits, `APP-HANDLE-REQUEST`.
- `tests/file_feasibility_test.rkt` (3 tests): native MDL `OPEN`/`READSTRING` limitations, `FILE-READ-BYTES` + `BYTES-UTF8-VALID?` HTML/UTF-8/LF/CRLF/empty preservation, security boundaries (traversal, oversized, escaping symlink, directory, FIFO, invalid UTF-8).
- `tests/integration_test.rkt` (5 tests):
  - HTTP/1.0 & 1.1, `GET` & `HEAD`, query split, `404`/`405`/`400`/`501`/`413`/`431`, `8191`/`8192`/`8193`/split `\r\n\r\n`/extra trailing bytes, abrupt EOF, partial EOF, idle timeout (`408`), silent timeout, slow-trickle 5000 ms deadline (`408`), repeated requests, `SIGINT` & port release.
  - Rich H1–H6/lists/links/entities/UTF-8/LF+CRLF fixture, live update on same PID, 0-byte file, traversal & encoded traversal `404`, missing file `404`, >1 MiB `500`, invalid UTF-8 `500`, escaping symlink `500`, directory `500`, FIFO `500`, `chmod 000` unreadable `500`.
  - Controlled 8 MiB HTTP stalled-reader backpressure `WRITE-TIMEOUT` + recovery on subsequent `GET /about.html` + `0` leaked listeners/connections.
  - Occupied port startup failure.
  - Default port `9890` verified with bounded `curl --max-time 5 --fail` matching `www/index.html` byte-for-byte.

## Browser Acceptance (Section 8.F)

Verified via Antigravity `browser` subagent (`77c64721-ca01-40c4-a9e6-2bd6dd865f29`, confirmed by host `BROWSER_HOST_FACTS` visiting `http://localhost:9890`, `blocked_origins: none`):
1. `http://localhost:9890/`: rendered `<h1>` `"Hello from MDL"`, two `<h2>` headings, clickable `href="/about.html"`, `href="#architecture"`, external `href`s `https://github.com/quaat/mdl-racket` and `https://github.com/quaat/mdl-websrv`, and UTF-8 `æ, ø, å — naïve café` (screenshot `final_step_6.png`).
2. Clicked `/about.html` -> `http://localhost:9890/about.html` rendered `<h1>` `"About mdl-websrv"`, UTF-8 `Blåbærsyltetøy`, and `href="/"` link back to `/`; clicked back to `/`.
3. Temporarily appended `<p id="live-check">Live update verified without restart.</p>` to `www/index.html` while server stayed running, reloaded `http://localhost:9890/`, confirmed `<p id="live-check">` rendered in DOM (screenshot `final_step_14.png`), then restored `www/index.html` and stopped server.

## Adversarial Review

See [H4-adversarial-review.md](H4-adversarial-review.md) — 0 CRITICAL, 2 HIGH, 2 LOW (fixed in H4); remaining documentation/CI/metadata items addressed in H5.

## Gate Result: **PASS**
