# Evidence — Gate H5: Reproducible Delivery

- **Date:** 2026-12-01
- **Upstream `mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4` (clean `git archive` verified; sibling working tree untouched with only pre-existing `M mdl/lang/reader.rkt`)
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **OS:** Linux (`x86_64`)
- **curl:** `curl 8.14.1`
- **GNU Make:** `GNU Make 4.4.1`

## Deliverables Verified

1. **[.github/workflows/ci.yml](../../.github/workflows/ci.yml):** GitHub Actions workflow installing Racket `9.3`, checking out pinned `quaat/mdl-racket` `c75c232cd2d05177ac9605525158b89eb42295c4`, `timeout-minutes: 15`, running `make check MDL_RACKET_DIR=../mdl-racket`. *(Hosted CI has not executed because pushing without maintainer authorization is prohibited.)*
2. **Portability & metadata ([info.rkt](../../info.rkt), [AGENTS.md](../../AGENTS.md), [README.md](../../README.md), [docs/ARCHITECTURE.md](../../docs/ARCHITECTURE.md)):** Machine-specific absolute paths removed; `info.rkt` updated (`'use-pkg-name`) with explicit `PLTCOLLECTS` sibling-dependency note; `AGENTS.md` updated with Phase II policy and explicit prohibition against migrating MDL code to Racket; `README.md` updated with Phase II architecture, clean-checkout instructions, `curl ... --output ... && cmp`, header/link checks, and licensing status.
3. **Review disposition ([docs/reviews/phase2-review-disposition.md](../reviews/phase2-review-disposition.md)):** All findings F01–F11 resolved and verified; F12 (`LICENSE` choice: `mdl-racket` is `MIT No Attribution` for harness/runtime while external Confusion reference is GPLv3) documented as a maintainer action without unilaterally creating a `LICENSE` file.

## Verification Commands & Observed Results

### 1. Clean Upstream Checkout (`git archive` of `c75c232`)

```bash
rm -rf /tmp/mdl-racket-clean && mkdir -p /tmp/mdl-racket-clean && \
git -C /home/thomas/project/quaat/mdl-racket archive c75c232cd2d05177ac9605525158b89eb42295c4 | tar -x -C /tmp/mdl-racket-clean && \
make check MDL_RACKET_DIR=/tmp/mdl-racket-clean && rm -rf /tmp/mdl-racket-clean
```

Exit code: `0` — `19 tests passed`.

### 2. Default Local Verification (`make check`)

```bash
make check
```

Exit code: `0` — `19 tests passed`.

## Gate Result: **PASS** (local delivery complete; hosted CI pending maintainer push; `LICENSE` pending maintainer decision)
