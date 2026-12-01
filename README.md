# `mdl-websrv` — An HTTP/1.1 Web Server Written in MDL

`mdl-websrv` is a minimal, functional HTTP/1.1 web server written in the **MDL** programming language (MIT's 1970s Lisp-descended language, famously used to write the original mainframe *Zork*) running on [`mdl-racket`](../mdl-racket).

It demonstrates MDL as a network-connected application language: server startup, the accept loop, bounded connection reading, HTTP request parsing and validation, method/path dispatch, HTTP response serialization, and the `"hello from MDL"` payload are all implemented in `#lang mdl` ([src/http.mdl](src/http.mdl) and [src/server.mdl](src/server.mdl)). Racket provides only the minimal TCP socket primitives and process lifecycle wrapper.

## Relationship to `mdl-racket`

- `mdl-racket` is consumed **read-only** via `PLTCOLLECTS` (`MDL_RACKET_DIR ?= ../mdl-racket`) without requiring global `raco pkg install`.
- No files in `mdl-racket` are modified by this project.

## Prerequisites

- **Racket** (tested on `v9.3 [cs]`)
- **GNU Make** (tested on `4.4.1`)
- **`curl`** (tested on `8.14.1`)
- Sibling checkout of `mdl-racket` at `../mdl-racket` (tested at commit `c75c232cd2d05177ac9605525158b89eb42295c4`)

## Quick Start

Verify the toolchain and compile Racket modules:

```bash
make setup
```

Start the server in the foreground on `http://127.0.0.1:9890`:

```bash
make run
```

Or run directly with Racket (without `make`):

```bash
PLTCOLLECTS="/home/thomas/project/quaat/mdl-racket:" racket src/main.rkt
```

Wait for the readiness line:

```text
MDL HTTP server listening on http://127.0.0.1:9890
```

Stop the server cleanly with `Ctrl+C` (`SIGINT`), which prints `Shutting down MDL HTTP server...` and releases the listening socket.

## Calling the Server

Using `curl`:

```bash
curl --fail --silent --show-error http://localhost:9890/
```

Response body (exact 14 bytes, no trailing newline):

```text
hello from MDL
```

Full HTTP response (`curl -i http://localhost:9890/`):

```http
HTTP/1.1 200 OK
Content-Type: text/plain; charset=utf-8
Content-Length: 14
Connection: close

hello from MDL
```

You can also open `http://localhost:9890/` in a web browser.

Supported routes and error responses:

| Request | Status | Notes |
|---|---|---|
| `GET /` | `200 OK` | Exact body `hello from MDL` (`HTTP/1.0` & `HTTP/1.1`) |
| `GET /unknown` | `404 Not Found` | Unknown path |
| `POST /` (non-`GET` on `/`) | `405 Method Not Allowed` | Includes `Allow: GET` header |
| Malformed / oversized / incomplete | `400 Bad Request` | Rejects bad syntax, bare newlines, > 8192-byte headers |

## Running Tests

Run the unit and integration test suites:

```bash
make test
```

Run the full verification suite (`setup`, standalone `#lang mdl` check, and all tests):

```bash
make check
```

Clean generated `compiled/` artifacts:

```bash
make clean
```

## Architecture

```text
HTTP client (curl / browser)
    |
    | TCP / HTTP (127.0.0.1:9890)
    v
Racket Host Layer (src/tcp_bridge.rkt, src/main.rkt)
    |  - TCP-LISTEN, TCP-LISTENER-PORT, TCP-ACCEPT,
    |    TCP-READ, TCP-WRITE, TCP-CLOSE, TCP-CLOSE-LISTENER
    |  - NEWTYPE handles: TCP-LISTENER, TCP-CONN (PRIMTYPE FIX)
    |  - CLI flags, custodian & Ctrl+C cleanup
    v
MDL Application (src/server.mdl, src/http.mdl)
    |  - START-SERVER, HANDLE-CONNECTION, READ-HTTP-REQUEST
    |  - HTTP-PARSE-REQUEST, HTTP-DISPATCH, HTTP-BUILD-RESPONSE
    |  - Payload: "hello from MDL"
```

### Example MDL Implementation (`src/http.mdl`)

```mdl
<SETG HTTP-CRLF <STRING <ASCII 13> <ASCII 10>>>
<SETG HTTP-RESPONSE-BODY "hello from MDL">

<DEFINE HTTP-BUILD-RESPONSE (STATUS-LINE BODY "OPT" (EXTRA-HEADERS ""))
  <STRING "HTTP/1.1 " .STATUS-LINE ,HTTP-CRLF
          "Content-Type: text/plain; charset=utf-8" ,HTTP-CRLF
          "Content-Length: " <UNPARSE <LENGTH .BODY>> ,HTTP-CRLF
          .EXTRA-HEADERS
          "Connection: close" ,HTTP-CRLF
          ,HTTP-CRLF
          .BODY>>

<DEFINE HTTP-DISPATCH (RAW)
  <PROG ((PARSED <HTTP-PARSE-REQUEST .RAW>))
    <COND (<NOT .PARSED>
           <HTTP-BUILD-RESPONSE "400 Bad Request" "Bad Request">)
          (<AND <=? <NTH .PARSED 2> "/">
                <=? <NTH .PARSED 1> "GET">>
           <HTTP-BUILD-RESPONSE "200 OK" ,HTTP-RESPONSE-BODY>)
          (<=? <NTH .PARSED 2> "/">
           <HTTP-BUILD-RESPONSE "405 Method Not Allowed"
                                "Method Not Allowed"
                                <STRING "Allow: GET" ,HTTP-CRLF>>)
          (T
           <HTTP-BUILD-RESPONSE "404 Not Found" "Not Found">)>>>
```

## MDL vs. Racket & Modern Extensions

- **Implemented in MDL ([src/http.mdl](src/http.mdl), [src/server.mdl](src/server.mdl)):**
  - Server startup (`START-SERVER`), bind error reporting, readiness output, accept loop.
  - Bounded request reading (`READ-HTTP-REQUEST`, 8192-byte header cap, 2000 ms read timeout), connection closing (`HANDLE-CONNECTION`).
  - HTTP request line and header parsing/validation (`HTTP-PARSE-REQUEST`), method/path routing (`HTTP-DISPATCH`), CRLF response formatting and dynamic `Content-Length` (`HTTP-BUILD-RESPONSE`), and `"hello from MDL"`.
- **Implemented in Racket ([src/tcp_bridge.rkt](src/tcp_bridge.rkt), [src/main.rkt](src/main.rkt)):**
  - OS TCP socket primitives and handle tracking (`tcp-bridge`).
  - Loading `.mdl` files into an isolated `mdl-context` (`load-mdl-file!`).
  - CLI `--host` / `--port` parsing, stdout line buffering, custodian and `SIGINT` cleanup.
- **Modern Extensions Beyond Historical MDL:**
  - `TCP-LISTENER` and `TCP-CONN` (`NEWTYPE` over `FIX`, i.e., `PRIMTYPE WORD`) and the seven `TCP-*` SUBRs. Historical MDL syntax, datatypes, and control semantics (`PROG`, `REPEAT`, `RETURN`, `COND`, `SUBSTRUC`, `MEMBER`, `ASCII`, `UNPARSE`, `#FALSE`) are preserved unchanged.

## Current Limitations and Non-Goals

- Sequential, blocking single-connection server (`Connection: close` only, no keep-alive or worker pool).
- Per-read `2000 ms` timeout resets on each received chunk (not a cumulative request deadline).
- `Content-Length` uses MDL `<LENGTH .BODY>` (character count), which matches UTF-8 byte length for ASCII payloads such as `"hello from MDL"`.
- No TLS, authentication, databases, templating, WebSockets, or full RFC 9110/9112 compliance.
- Proof of concept only — not intended for production or untrusted internet exposure.

## Documentation & Evidence

- [Architecture](docs/ARCHITECTURE.md)
- [Development Plan](docs/DEVELOPMENT-PLAN.md)
- [Project Status](docs/STATUS.md)
- [ADRs](docs/adr/)
- [Gate Evidence (G0–G5)](docs/evidence/)
