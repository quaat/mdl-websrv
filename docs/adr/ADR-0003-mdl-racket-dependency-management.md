# ADR-0003: Dependency Management and Compatibility with `mdl-racket`

## Context

`raco pkg show` shows that `mdl-racket` is not installed as a global or user-scoped Racket package; it lives as a sibling checkout at `/home/thomas/project/quaat/mdl-racket`. Additionally, `mdl-racket` has a pre-existing unstaged modification in `mdl/lang/reader.rkt` and must remain untouched.

## Alternatives

1. Require `raco pkg install --link` globally on the user's machine. (Modifies global user Racket package configuration.)
2. Resolve `MDL_RACKET_DIR ?= ../mdl-racket` and prepend its absolute path to `PLTCOLLECTS` in `Makefile`, scripts, and test invocations.

## Decision

Choose Alternative 2 (`PLTCOLLECTS="$(abspath ../mdl-racket):$PLTCOLLECTS"`). `Makefile` sets this automatically for `setup`, `run`, `test`, and `check`, and documentation provides the explicit `PLTCOLLECTS=... racket ...` command for direct execution.

## Consequences

- Non-destructive, repeatable, and requires no global package installation or root permissions.
- Verified compatible with Racket `v9.3 [cs]` and `mdl-racket` commit `c75c232cd2d05177ac9605525158b89eb42295c4`.
