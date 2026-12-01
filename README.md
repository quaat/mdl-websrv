# `mdl-websrv` — A File-Backed HTML Web Server Written in MDL

`mdl-websrv` is a small, file-backed HTTP/1.1 HTML web server written in the **MDL** programming language (MIT's 1970s Lisp-descended language, used for original mainframe *Zork*) running on [`mdl-racket`](https://github.com/quaat/mdl-racket).

It demonstrates MDL as a network-connected application language serving editable HTML5 pages (`www/index.html` and `www/about.html`) on `127.0.0.1:9890`: HTTP request parsing, RFC 9110/9112 header/framing validation, monotonic request deadlines, explicit routing, `Content-Length` calculation, and HTTP response serialization all execute in `#lang mdl`. Racket supplies only low-level OS primitives (TCP sockets, monotonic clock, bounded regular-file byte reads, UTF-8 validation, CLI flags, and custodian cleanup).

## Relationship to `mdl-racket`

- `mdl-racket` is consumed **read-only** via `PLTCOLLECTS` (`MDL_RACKET_DIR ?= ../mdl-racket`) without requiring global `raco pkg install`.
- No files in `mdl-racket` are modified.

## Prerequisites

- **Racket** (tested on `v9.3 [cs]`)
- **GNU Make** (tested on `4.4.1`)
- **`curl`** (tested on `8.14.1`)
- Clean sibling checkout of `mdl-racket` at `../mdl-racket` (verified against commit `c75c232cd2d05177ac9605525158b89eb42295c4`)

Clean-checkout setup example:

```bash
git clone https://github.com/quaat/mdl-racket.git ../mdl-racket
git -C ../mdl-racket checkout c75c232cd2d05177ac9605525158b89eb42295c4
cd mdl-websrv
make check
```

## Quick Start

Verify prerequisites and compile Racket modules:

```bash
make setup
```

Start the server in the foreground on `http://127.0.0.1:9890`:

```bash
make run
```

Or run directly with Racket using a portable dependency path:

```bash
PLTCOLLECTS="$(cd ../mdl-racket && pwd):" racket src/main.rkt
```

Optional CLI flags: `--host <addr>` (default `127.0.0.1`), `--port <port>` (default `9890`, `0` for ephemeral), `--doc-root <dir>` (default `../www` relative to `src/main.rkt`).

Wait for the readiness line:

```text
MDL HTTP server listening on http://127.0.0.1:9890
```

Stop the server cleanly with `Ctrl+C` (`SIGINT`), which prints `Shutting down MDL HTTP server...` and releases all sockets.

## Calling and Verifying the Server

Verify byte-identical file-backed serving of `www/index.html`:

```bash
curl --fail --silent --show-error \
    http://localhost:9890/ \
    --output /tmp/mdl-index-response.html

cmp www/index.html /tmp/mdl-index-response.html
```

Inspect response headers and test internal links (`/` and `/about.html`):

```bash
curl -i --fail --silent --show-error http://localhost:9890/
curl -I --fail --silent --show-error http://localhost:9890/
curl -i --fail --silent --show-error http://localhost:9890/about.html
```

Expected headers on `GET /` and `GET /about.html`:

```http
HTTP/1.1 200 OK
Content-Type: text/html; charset=utf-8
Content-Length: <exact file bytes>
Cache-Control: no-store
Connection: close
```

Open `http://localhost:9890/` in a browser to view the rendered page, navigate to `/about.html` and back, or edit `www/index.html` and reload to observe live updates without restarting.

Implemented routes and status responses:

| Request / Condition | Status | Notes |
|---|---|---|
| `GET /`, `GET /index.html`, `GET /index.html?v=2` | `200 OK` | Reads `www/index.html` on every request |
| `GET /about.html` | `200 OK` | Reads `www/about.html` on every request |
| `HEAD` on any route | Same metadata as `GET` | Exact `Content-Length`, empty body |
| `GET /unknown` or traversal paths | `404 Not Found` | Explicit route allowlist only |
| `POST /` (non-`GET`/`HEAD` on mapped route) | `405 Method Not Allowed` | Includes `Allow: GET, HEAD` |
| Malformed syntax, bad `Host`, `obs-fold` | `400 Bad Request` | Strict ASCII headers, `HTTP/1.1` `Host` required |
| Partial / slow-trickle timeout (`> 5s` deadline) | `408 Request Timeout` | Silent 0-byte timeout closes quietly |
| Non-zero `Content-Length` | `413 Content Too Large` | No request-body handling |
| Request headers `> 8192` bytes | `431 Request Header Fields Too Large` | Inclusive of `\r\n\r\n` |
| `Transfer-Encoding` or `Upgrade` | `501 Not Implemented` | `TE` + `CL` together yields `400` |
| Oversized (`> 1 MiB`), symlink, FIFO, invalid UTF-8 | `500 Internal Server Error` | No host paths or stack traces disclosed |

## Running Tests

```bash
make test    # Run tcp_bridge, http_unit, file_feasibility, and integration tests
make check   # Run setup, standalone #lang mdl hello_check, and make test
make clean   # Remove compiled/ directories
```

## Architecture

```text
HTTP client (browser / curl)
    |
    | TCP / HTTP (127.0.0.1:9890)
    v
Racket Host Layer (src/tcp_bridge.rkt, src/host_ext.rkt, src/main.rkt)
    |  - TCP-LISTEN, TCP-LISTENER-PORT, TCP-ACCEPT, TCP-READ, TCP-WRITE,
    |    TCP-CLOSE, TCP-CLOSE-LISTENER (NEWTYPE TCP-LISTENER / TCP-CONN)
    |  - CLOCK-MONOTONIC-MS, FILE-READ-BYTES (lstat S_IFREG), BYTES-UTF8-VALID?
    |  - CLI flags (--host, --port, --doc-root), custodian & Ctrl+C cleanup
    v
MDL Application (src/server.mdl, src/http.mdl, src/app.mdl)
    |  - START-SERVER, HANDLE-CONNECTION (UNWIND), READ-HTTP-REQUEST (5s deadline)
    |  - HTTP-PARSE-REQUEST, HTTP-VALIDATE-META, HTTP-BUILD-RESPONSE
    |  - APP-ROUTE-FILE, APP-HANDLE-REQUEST -> www/index.html, www/about.html
```

### Example MDL Routing (`src/app.mdl`)

```mdl
<DEFINE APP-ROUTE-FILE (PATH)
  <COND (<OR <=? .PATH "/"> <=? .PATH "/index.html">> "index.html")
        (<=? .PATH "/about.html"> "about.html")
        (T %<>)>>

<DEFINE APP-HANDLE-REQUEST (REQ)
  <PROG ((METHOD <NTH .REQ 1>) (PATH <NTH .REQ 3>)
         (HEAD? <=? <NTH .REQ 1> "HEAD">) FILENAME CONTENT)
    <SET FILENAME <APP-ROUTE-FILE .PATH>>
    <COND (<NOT .FILENAME>
           <HTTP-BUILD-RESPONSE "404 Not Found" "text/plain; charset=utf-8" "Not Found" "" .HEAD?>)
          (<AND <N=? .METHOD "GET"> <N=? .METHOD "HEAD">>
           <HTTP-BUILD-RESPONSE "405 Method Not Allowed" "text/plain; charset=utf-8"
                                "Method Not Allowed" <STRING "Allow: GET, HEAD" ,HTTP-CRLF> .HEAD?>)
          (T
           <SET CONTENT <FILE-READ-BYTES .FILENAME ,APP-MAX-DOC-BYTES>>
           ...
           <HTTP-BUILD-RESPONSE "200 OK" "text/html; charset=utf-8"
                                .CONTENT <STRING "Cache-Control: no-store" ,HTTP-CRLF> .HEAD?>)>>>
```

## MDL vs. Racket & Modern Extensions

- **Implemented in MDL ([src/http.mdl](src/http.mdl), [src/app.mdl](src/app.mdl), [src/server.mdl](src/server.mdl)):**
  Server lifecycle, accept loop, idle/absolute deadlines, `UNWIND` connection cleanup, RFC 9110/9112 parsing, `Host`/framing validation, explicit route table, file-read control flow, MIME/status selection, byte `Content-Length`, and CRLF serialization.
- **Implemented in Racket ([src/tcp_bridge.rkt](src/tcp_bridge.rkt), [src/host_ext.rkt](src/host_ext.rkt), [src/main.rkt](src/main.rkt)):**
  OS TCP primitives (`write-bytes-avail*` + `tcp-abandon-port`), monotonic millisecond clock, bounded `lstat`-verified file reads, UTF-8 byte validation, `.mdl` namespace loading, CLI parsing, and custodian/`SIGINT` cleanup.
- **Modern Extensions Beyond Historical MDL:**
  `TCP-LISTENER` and `TCP-CONN` (`NEWTYPE` over `FIX`), `TCP-*`, `CLOCK-MONOTONIC-MS`, `FILE-READ-BYTES`, and `BYTES-UTF8-VALID?`. Historical MDL `OPEN`/`READSTRING` (static SHA-256 allowlist, `!` escaping, 7-bit ASCII) and all historical semantics in `mdl-racket` remain untouched.

## Current Limitations and Non-Goals

- Sequential, single-connection blocking loop (`Connection: close` only).
- Strict ASCII-only HTTP header values (`obs-text` `0x80..0xFF` rejected in headers, while UTF-8 is preserved in HTML bodies); origin-form request-targets only.
- Document root `www/` must be maintained by a trusted local operator; maximum document size is `1 MiB`.
- No TLS, authentication, databases, templating, WebSockets, or standalone `raco pkg install` without `mdl-racket`.
- No `LICENSE` file has been selected yet (pending maintainer decision).

## Documentation & Evidence

- [Architecture](docs/ARCHITECTURE.md)
- [Development Plan](docs/DEVELOPMENT-PLAN.md)
- [Phase II Review Disposition](docs/reviews/phase2-review-disposition.md)
- [Project Status](docs/STATUS.md)
- [ADRs](docs/adr/) (`ADR-0001`–`ADR-0008`)
- [Evidence](docs/evidence/) (`G0`–`G5`, `H0`–`H5`)
