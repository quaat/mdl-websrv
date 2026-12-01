# ADR-0006: Monotonic Clock and Request/Write Deadlines

## Context

In Phase I, `READ-HTTP-REQUEST` enforced only a per-read `2000 ms` idle timeout, allowing a slow-trickle client sending 1 byte every 1.9 seconds to hold the sequential accept loop indefinitely. Furthermore, `TCP-WRITE` used blocking `write-bytes` + `flush-output`, risking indefinite blocking if a client stopped reading. Finally, `mdl-racket`'s built-in `TIME` returns a synthetic call counter (`1.0, 2.0, ...`) rather than elapsed time, and `GETTIMEDATE` has only 1-second wall-clock resolution.

## Alternatives

1. Implement request/write timeouts entirely inside Racket `TCP-READ`/`TCP-WRITE` loops. (Moves request deadline policy into Racket, violating MDL-first architecture.)
2. Add a single generic monotonic timing SUBR `CLOCK-MONOTONIC-MS` in `src/host_ext.rkt`, keep the 5000 ms request-header deadline calculation in MDL `READ-HTTP-REQUEST`, and add a bounded `timeout-ms` deadline to `TCP-WRITE` using `write-bytes-avail*` + `sync/timeout/enable-break` + `tcp-abandon-port`.

## Decision

Choose Alternative 2.
- `src/host_ext.rkt` exposes `CLOCK-MONOTONIC-MS` (non-negative `FIX` milliseconds from a monotonic clock).
- `src/server.mdl` enforces both `HTTP-IDLE-READ-TIMEOUT-MS` (`2000 ms`) and `HTTP-REQUEST-DEADLINE-MS` (`5000 ms`) in MDL, computing `MIN(idle, remaining_deadline)` on every `TCP-READ`.
- `TCP-WRITE` accepts an optional `timeout-ms` (default `5000 ms`, passed explicitly by MDL as `,HTTP-WRITE-TIMEOUT-MS`) using an absolute monotonic deadline and abandons timed-out ports (`tcp-abandon-port`) so `TCP-CLOSE` does not block trying to flush a stalled socket.

## Consequences

- Deadline policy stays in MDL (`src/http.mdl`, `src/server.mdl`), while Racket supplies only generic monotonic time and bounded socket writes.
- Neither a slow-trickle sender nor a non-reading receiver can stall the sequential server indefinitely.
