# Evidence — Gate G3: HTTP Service

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **curl:** `curl 8.14.1`

## Implementation

- [http.mdl](../../src/http.mdl): Pure MDL HTTP parser, header/request-line validator, dispatcher (`GET /` -> `200 OK`, `POST /` -> `405 Method Not Allowed` with `Allow: GET`, unknown path -> `404 Not Found`, malformed -> `400 Bad Request`), CRLF response serializer, dynamic `Content-Length`, and `"hello from MDL"` body.
- [server.mdl](../../src/server.mdl): MDL server entry point (`START-SERVER`), bounded request reader (`READ-HTTP-REQUEST`), connection handler (`HANDLE-CONNECTION`), and accept loop.
- [main.rkt](../../src/main.rkt): Minimal Racket CLI launcher (`--host`, `--port`), custodian/SIGINT cleanup, and stdout line buffering.

## Verification Command & Observed Output

Launched `src/main.rkt` on default `127.0.0.1:9890`, waited deterministically for readiness line on stdout, executed two successive `curl --fail --silent --show-error http://localhost:9890/` requests and `curl -i --silent --show-error http://localhost:9890/`, then sent `SIGINT`:

```text
READINESS: MDL HTTP server listening on http://127.0.0.1:9890
(CURL1: (#t hello from MDL))
(CURL2: (#t hello from MDL))
(CURL-I: (#t HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 14\r\nConnection: close\r\n\r\nhello from MDL))
EXIT: 0
STDOUT-TAIL: Shutting down MDL HTTP server...
```

Note: Each sandboxed `run_command` uses its own network namespace, so `curl` and the server subprocess ran within the same `run_command` process tree.

## Gate Result: **PASS**
