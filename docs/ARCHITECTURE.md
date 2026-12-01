# Architecture — `mdl-websrv`

## Overview

`mdl-websrv` is a sequential, connection-close HTTP/1.1 file-backed HTML web server written in `#lang mdl` executing on `mdl-racket`. Racket provides only low-level OS primitives (TCP sockets, monotonic milliseconds, bounded regular-file reads, UTF-8 byte validation, CLI flags, and custodian cleanup).

```text
HTTP client (browser / curl)
    |
    | TCP / HTTP (127.0.0.1:9890)
    v
Racket Host Interop Layer
    |-- src/tcp_bridge.rkt : TCP-LISTEN, TCP-LISTENER-PORT, TCP-ACCEPT,
    |                        TCP-READ, TCP-WRITE (bounded), TCP-CLOSE,
    |                        TCP-CLOSE-LISTENER; NEWTYPE TCP-LISTENER / TCP-CONN
    |-- src/host_ext.rkt   : CLOCK-MONOTONIC-MS, FILE-READ-BYTES (lstat S_IFREG),
    |                        BYTES-UTF8-VALID?
    |-- src/main.rkt       : --host, --port, --doc-root, custodian & SIGINT cleanup
    v
MDL Application Layer
    |-- src/server.mdl     : START-SERVER, HANDLE-CONNECTION (UNWIND + TCP-CLOSE),
    |                        READ-HTTP-REQUEST (8192 B cap, 2s idle / 5s total deadline)
    |-- src/http.mdl       : RFC 9110/9112 parser, tchar tokens, Host & framing checks,
    |                        query splitting, HEAD, CRLF & byte Content-Length serializer
    |-- src/app.mdl        : Explicit routes (/ , /index.html , /about.html) -> www/*.html,
                             per-request FILE-READ-BYTES, Cache-Control: no-store
```

## MDL vs. Racket Boundary

| Responsibility | Layer | Rationale |
|---|---|---|
| TCP socket bind/accept/read/write/close | Racket (`src/tcp_bridge.rkt`) | Historical MDL (`mdl-racket`) has no TCP socket built-ins |
| Monotonic millisecond elapsed time | Racket (`src/host_ext.rkt`) | MDL `TIME` is a call counter; `GETTIMEDATE` has 1 s resolution |
| Bounded regular-file byte read & UTF-8 check | Racket (`src/host_ext.rkt`) | Native `OPEN`/`READSTRING` require static SHA-256 allowlist, strip `!`, reject UTF-8 |
| CLI flags, relative `www/` resolution, custodian/SIGINT | Racket (`src/main.rkt`) | OS process & signal lifecycle |
| Accept loop, idle/absolute deadlines, `UNWIND` close | MDL (`src/server.mdl`) | Server lifecycle & deadline policy owned by MDL |
| RFC 9110/9112 request parsing, Host & framing checks | MDL (`src/http.mdl`) | Protocol interpretation owned by MDL |
| Explicit route table, MIME/status selection, `no-store` | MDL (`src/app.mdl`) | Website routing & content policy owned by MDL |
| Byte `Content-Length` (`<LENGTH .BODY>`) & CRLF serialization | MDL (`src/http.mdl`) | Symmetrical Latin-1 byte-string representation (`ADR-0005`) |

## Byte-Preserving Representation (`ADR-0005`)

All network and file strings use a 1-to-1 Latin-1 byte-to-character mapping (`0..255`). Consequently:
- Native MDL `<LENGTH .BODY>` equals exact transmitted octet count (including UTF-8 sequences like `æ`, `ø`, `å`, `—`, `🚀`).
- `<!DOCTYPE html>`, literal `!`, HTML entities, and LF/CRLF line endings pass through without re-encoding.
- `TCP-WRITE` rejects characters `> 255` with an explicit error, preventing accidental double UTF-8 encoding.
- `BYTES-UTF8-VALID?` verifies UTF-8 validity before serving `Content-Type: text/html; charset=utf-8`.

## Intentional HTTP Protocol Restrictions

- Sequential, single-connection loop; `Connection: close` only (no persistent connections or pipelining).
- Origin-form request-targets (`/path[?query]`, no `#` fragment) over `HTTP/1.1` (`Host` required, single, valid; port `0..65535`; bracketed IPv6 requires `:`) or `HTTP/1.0` (`Host` optional).
- Header names validated as RFC 9110 `tchar+` (case-insensitive); `obs-fold` rejected (`400`); header values restricted to printable ASCII (`32..126`) and HTAB (`9`) (strict ASCII-only header policy rejecting `obs-text`).
- Maximum request header block: `8192` bytes inclusive of terminating `\r\n\r\n` (`431 Request Header Fields Too Large` when exceeded or `>= 8192` non-terminated bytes arrive).
- Framing: `Transfer-Encoding` -> `501`, `TE`+`Content-Length` -> `400`, duplicate/invalid `CL` -> `400`, non-zero `CL` -> `413 Content Too Large`, `Upgrade` -> `501`.
- Deadlines: `2000 ms` idle read timeout, `5000 ms` absolute request-header deadline (`408 Request Timeout` on partial/slow-trickle timeout; silent 0-byte timeout closes quietly), `5000 ms` absolute write deadline (`write-bytes-avail*` + `tcp-abandon-port`).

## Document-Root Policy & Trust Model

- Explicit route table in `src/app.mdl` maps only `/`, `/index.html`, and `/about.html` to `index.html` and `about.html` (`APP-MAX-DOC-BYTES = 1048576`).
- `FILE-READ-BYTES` independently rejects path separators, `..`, leading `.`, symlinks, directories, and FIFOs/devices (`lstat` `S_IFREG`), verifies file identity across open, and caps reads at `max-bytes + 1`.
- Default `www/` is resolved relative to `src/main.rkt` (`define-runtime-path`) and must be maintained by a trusted local operator.
