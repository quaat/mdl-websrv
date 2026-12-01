# Evidence — Gate H0: Baseline and Clean Upstream Reproducibility

- **Date:** 2026-12-01
- **Reviewed `mdl-websrv` baseline commit:** `ee767ae82ebd738744f931acb8ffdfe0799d7cbd`
- **Upstream `mdl-racket` commit:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **OS:** Linux (`x86_64`)

## Source Inventory at Baseline

- Production MDL: `src/http.mdl`, `src/server.mdl`, `src/hello_check.mdl`
- Production Racket interop: `src/tcp_bridge.rkt`, `src/main.rkt`
- Tests: `tests/tcp_bridge_test.rkt`, `tests/http_unit_test.rkt`, `tests/integration_test.rkt`

## Clean Upstream Checkout Verification (F04)

Exported a clean, unmodified tree of `mdl-racket` at `c75c232cd2d05177ac9605525158b89eb42295c4` to `/tmp/mdl-racket-clean` via `git archive` and executed the full baseline check:

```bash
rm -rf /tmp/mdl-racket-clean && mkdir -p /tmp/mdl-racket-clean && \
git -C /home/thomas/project/quaat/mdl-racket archive c75c232cd2d05177ac9605525158b89eb42295c4 | tar -x -C /tmp/mdl-racket-clean && \
make check MDL_RACKET_DIR=/tmp/mdl-racket-clean && rm -rf /tmp/mdl-racket-clean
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

### Conclusion on Dirty Upstream `mdl/lang/reader.rkt`

The pre-existing uncommitted modification in the sibling `mdl-racket/mdl/lang/reader.rkt` (wrapping `#lang mdl` module forms in `(void ,form)`) does not affect `mdl-websrv` functionality because `mdl/lang/main.rkt` already uses `#%plain-module-begin`. All 12 baseline tests pass against a clean checkout of `c75c232cd2d05177ac9605525158b89eb42295c4`.

## Gate Result: **PASS**
