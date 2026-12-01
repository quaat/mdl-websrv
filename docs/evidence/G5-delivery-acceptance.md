# Evidence — Gate G5: Delivery Acceptance

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4` (only pre-existing `M mdl/lang/reader.rkt` present; unchanged)
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **curl:** `curl 8.14.1`
- **GNU Make:** `GNU Make 4.4.1`

## Full Verification Suite (`make check`)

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

## Live Port `9890` Acceptance Verification (`curl`)

Started server using documented command `PLTCOLLECTS="/home/thomas/project/quaat/mdl-racket:" racket src/main.rkt` and executed real `curl` requests against `http://localhost:9890/`:

```text
MDL HTTP server listening on http://127.0.0.1:9890
(GET1: (#t 14 hello from MDL))
(GET2: (#t 14 hello from MDL))
(GET-I: (#t 113 HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 14\r\nConnection: close\r\n\r\nhello from MDL))
(404: (#t 114 HTTP/1.1 404 Not Found\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 9\r\nConnection: close\r\n\r\nNot Found))
(405: (#t 145 HTTP/1.1 405 Method Not Allowed\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 18\r\nAllow: GET\r\nConnection: close\r\n\r\nMethod Not Allowed))
(EXIT: 0 Shutting down MDL HTTP server...)
```

## Gate Result: **PASS**
