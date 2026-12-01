# Project Status — `mdl-websrv`

## Environment Baseline

- **Date:** 2026-12-01
- **`mdl-racket` path:** `../mdl-racket` (sibling checkout; also verified against clean `git archive` export)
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
| H3 | File-backed HTML application | PASS | [H3-file-backed-html.md](evidence/H3-file-backed-html.md) |
| H4 | Adversarial reliability and review | PASS | [H4-reliability.md](evidence/H4-reliability.md), [H4-adversarial-review.md](evidence/H4-adversarial-review.md) |
| H5 | Reproducible delivery | PASS | [H5-reproducible-delivery.md](evidence/H5-reproducible-delivery.md) |

## Next Action

All Phase II local delivery gates (H0–H5) pass. Pending maintainer actions: review and authorize push (to run hosted GitHub Actions CI) and choose/add a `LICENSE` file (F12).
