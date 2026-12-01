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
| H1 | HTTP and network hardening | IN_PROGRESS | — |
| H2 | Byte representation and file-access feasibility | NOT RUN | — |
| H3 | File-backed HTML application | NOT RUN | — |
| H4 | Adversarial reliability and review | NOT RUN | — |
| H5 | Reproducible delivery | NOT RUN | — |

## Next Action

Implement Gate H1: `src/host_ext.rkt` (`CLOCK-MONOTONIC-MS`), bounded `TCP-WRITE` with `tcp-abandon-port`, byte-preserving Latin-1 representation, RFC 9110/9112 parser & framing validation, exact 8192-byte header limit (`431`), and `UNWIND` connection cleanup.
