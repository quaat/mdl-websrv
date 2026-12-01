# Architecture — `mdl-websrv`

## Overview

`mdl-websrv` demonstrates an HTTP/1.1 service whose application logic, request parsing, dispatch, response formatting, and server accept loop are written in MDL (`#lang mdl`), executing on the `mdl-racket` runtime. Racket provides only the minimal OS TCP socket primitives and process lifecycle wrapper.

```text
HTTP client (curl / browser)
    |
    | TCP / HTTP (127.0.0.1:9890)
    v
Racket TCP Bridge (src/tcp_bridge.rkt + src/main.rkt)
    |  - Host TCP primitives: TCP-LISTEN, TCP-LISTENER-PORT, TCP-ACCEPT,
    |    TCP-READ, TCP-WRITE, TCP-CLOSE, TCP-CLOSE-LISTENER
    |  - NEWTYPE handles: TCP-LISTENER, TCP-CONN (PRIMTYPE FIX)
    |  - Custodian & SIGINT/Ctrl+C cleanup
    v
MDL Server & HTTP Application (src/server.mdl + src/http.mdl)
    |
    +-- START-SERVER (accept loop, readiness output)
    +-- HANDLE-CONNECTION / READ-HTTP-REQUEST (bounded read, timeout, close)
    +-- HTTP-PARSE-REQUEST (CRLFCRLF framing, request line & header validation)
    +-- HTTP-DISPATCH (GET / -> 200, POST / -> 405, unknown -> 404, bad -> 400)
    +-- HTTP-BUILD-RESPONSE (CRLF headers, dynamic Content-Length, "hello from MDL")
```

## MDL vs. Racket Boundary

| Responsibility | Layer | Rationale |
|---|---|---|
| TCP socket bind/accept/read/write/close | Racket (`src/tcp_bridge.rkt`) | Historical MDL (`mdl-racket`) has no TCP socket built-ins |
| Process CLI flags, stdout line buffering, custodian/SIGINT shutdown | Racket (`src/main.rkt`) | OS process & signal handling |
| Loading `#lang mdl` files into a fresh `mdl-context` | Racket (`src/tcp_bridge.rkt`) | Host module/namespace orchestration |
| Listener startup error reporting & accept loop | MDL (`src/server.mdl`) | Server lifecycle owned by MDL |
| Bounded request accumulation & connection close | MDL (`src/server.mdl`) | Connection management owned by MDL |
| HTTP request parsing & syntax validation | MDL (`src/http.mdl`) | Protocol interpretation in MDL |
| Method/path routing (`GET /`, `404`, `405`, `400`) | MDL (`src/http.mdl`) | Dispatch logic in MDL |
| HTTP response serialization & `hello from MDL` payload | MDL (`src/http.mdl`) | Application logic & payload in MDL |

## Historical MDL vs. Modern Extensions

- **Historical MDL facilities used:** `DEFINE`, `PROG`, `REPEAT`, `RETURN`, `COND`, `AND`, `OR`, `NOT`, `SET`, `SETG`, `LVAL`, `GVAL`, `NEWTYPE`, `CHTYPE`, `TYPE`, `STRING`, `SUBSTRUC`, `MEMBER`, `REST`, `NTH`, `LENGTH`, `ASCII`, `UNPARSE`, `PRINC`, `CRLF`, `=?`, `N=?`, `L?`, `G?`, `G=?`, `#FALSE`, `VECTOR`.
- **Modern host extensions:** `TCP-LISTENER` and `TCP-CONN` (`NEWTYPE`s over `FIX`) and the seven `TCP-*` SUBRs registered via `mdl-define-subr!`.

## Robustness & Resource Management

- **Loopback default:** Binds `127.0.0.1:9890` by default.
- **Bounded reads & timeouts:** `READ-HTTP-REQUEST` limits request headers/body buffered to `8192` bytes and enforces a `2000 ms` per-read timeout via `TCP-READ`.
- **Binary-safe decoding:** `TCP-READ` decodes raw socket bytes with `bytes->string/latin-1` (total 1-to-1 byte-to-char mapping), ensuring invalid UTF-8 bytes reach MDL's parser as `400 Bad Request` rather than throwing host decoding errors.
- **Resource cleanup:** MDL closes every accepted connection after handling (`TCP-CLOSE`) and closes the listener on loop exit (`TCP-CLOSE-LISTENER`). `src/main.rkt` wraps execution in a Racket custodian, `dynamic-wind`, and `exn:break?` handler so `Ctrl+C` cleanly releases all sockets.
