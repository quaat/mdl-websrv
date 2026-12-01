# Project Status — `mdl-websrv`

## Environment Baseline

- **Date:** 2026-12-01
- **`mdl-racket` path:** `/home/thomas/project/quaat/mdl-racket`
- **`mdl-racket` Git HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4` (pre-existing unstaged edit in `mdl/lang/reader.rkt` preserved untouched)
- **Racket:** `Welcome to Racket v9.3 [cs].`
- **OS:** Linux (`x86_64`)
- **curl:** `8.14.1`

## Delivery Gates

| Gate | Description | Status | Evidence |
|---|---|---|---|
| G0 | Architecture feasibility | PASS | [G0-feasibility.md](evidence/G0-feasibility.md) |
| G1 | MDL application execution | PASS | [G1-mdl-execution.md](evidence/G1-mdl-execution.md) |
| G2 | MDL-controlled networking | PASS | [G2-tcp-networking.md](evidence/G2-tcp-networking.md) |
| G3 | HTTP service | PASS | [G3-http-service.md](evidence/G3-http-service.md) |
| G4 | Application reliability & review | PASS | [G4-reliability.md](evidence/G4-reliability.md), [G4-independent-review.md](evidence/G4-independent-review.md) |
| G5 | Delivery acceptance | PASS | [G5-delivery-acceptance.md](evidence/G5-delivery-acceptance.md) |

## Phase II Delivery Gates (H0–H5)

| Gate | Description | Status | Evidence |
|---|---|---|---|
| H0 | Baseline and reproducibility | PASS | [H0-baseline-reproducibility.md](evidence/H0-baseline-reproducibility.md), [phase2-review-disposition.md](reviews/phase2-review-disposition.md) |
| H1 | HTTP and network hardening | PASS | [H1-http-network-hardening.md](evidence/H1-http-network-hardening.md) |
| H2 | Byte representation and file-access feasibility | PASS | [H2-byte-and-file-feasibility.md](evidence/H2-byte-and-file-feasibility.md) |
| H3 | File-backed HTML application | IN_PROGRESS | — |
| H4 | Adversarial reliability and review | NOT RUN | — |
| H5 | Reproducible delivery | NOT RUN | — |

## Next Action

Implement Gate H3: `src/app.mdl`, `www/index.html`, `www/about.html`, update `src/server.mdl` and `src/main.rkt` (`--doc-root`), add `ADR-0008`, and verify file-backed HTML serving & live updates.
