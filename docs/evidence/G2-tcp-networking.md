# Evidence — Gate G2: MDL-Controlled Networking

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`

## Implementation

- [tcp_bridge.rkt](../../src/tcp_bridge.rkt): Minimal general-purpose TCP bridge exporting `TCP-LISTENER` / `TCP-CONN` (`NEWTYPE` over `FIX`, i.e., `PRIMTYPE WORD`), 7 `TCP-*` SUBRs (`TCP-LISTEN`, `TCP-LISTENER-PORT`, `TCP-ACCEPT`, `TCP-READ`, `TCP-WRITE`, `TCP-CLOSE`, `TCP-CLOSE-LISTENER`), `tcp-bridge-close-all!`, `tcp-bridge-stats`, and `load-mdl-file!`. Zero HTTP logic.
- [tcp_bridge_test.rkt](../../tests/tcp_bridge_test.rkt): Verifies MDL-controlled TCP listen, accept, read, write, and close over loopback TCP, occupied-port failure (`#FALSE ("LISTEN-FAILED" ...)`), timeout (`#FALSE ("TIMEOUT")`), EOF (`""`), non-UTF-8 byte pass-through, closed-peer write error (`#FALSE ("WRITE-FAILED" ...)`), handle type safety, and leak-free cleanup (`0` listeners, `0` connections).

## Command & Output

```bash
PLTCOLLECTS="/home/thomas/project/quaat/mdl-racket:" raco test tests/tcp_bridge_test.rkt
```

Exit code: `0`

```text
raco test: (file "tests/tcp_bridge_test.rkt")
5 tests passed
```

## Gate Result: **PASS**
