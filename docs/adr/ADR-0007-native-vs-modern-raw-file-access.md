# ADR-0007: Native MDL File Access vs. Modern Raw-File Extension

## Context

Phase II requires serving an editable HTML5 website (`www/index.html`, `www/about.html`) on every request without restarting the server, preserving `<!DOCTYPE html>`, literal `!`, HTML entities, UTF-8 characters (`æ`, `ø`, `å`, etc.), LF/CRLF line endings, and 0-byte empty files.

Experimental investigation of `mdl-racket`'s native `OPEN` / `READSTRING` primitives (`mdl/runtime/core.rkt:2512-2644, 4715-4810` and `tests/file_feasibility_test.rkt`) establishes three structural incompatibilities:
1. **Static allowlist & SHA-256 pinning:** `OPEN "READ"` rejects any file not pre-registered at `make-mdl-context` construction time in `mdl-read-only-file` with an exact `size` (`1..1048576`) and `sha256` hash. It also forbids 0-byte files (`size >= 1`) and rejects live edits.
2. **Exclamation-mark escaping:** Historical `READSTRING` treats `!` as an escape prefix (`<!DOCTYPE html>` reads as `<DOCTYPE html>`).
3. **7-bit ASCII restriction:** `READSTRING` raises `non-ASCII character (code ...) in channel input is not supported` on any UTF-8 byte `> 127`.

## Alternatives

1. Modify `mdl-racket` to disable allowlist/hash checks, `!` escaping, and ASCII checks in `OPEN`/`READSTRING`. (Rejected: violates both read-only upstream dependency rules and historical MDL semantics.)
2. Add a minimal modern raw-file SUBR `FILE-READ-BYTES (rel-name max-bytes)` and generic `BYTES-UTF8-VALID? (byte-str)` in `src/host_ext.rkt`, leaving route mapping, size policy, UTF-8 disposition, and HTTP error responses in MDL (`src/app.mdl`).

## Decision

Choose Alternative 2.
- `FILE-READ-BYTES` accepts a single safe relative filename and `max-bytes`, checks via `lstat` (`file-or-directory-stat path #t`) that the target is a genuine regular file (`S_IFREG`, rejecting symlinks, directories, FIFOs, and devices before opening), verifies file identity across open, and reads at most `max-bytes + 1` bytes into a Latin-1 byte-string (`ADR-0005`).
- `BYTES-UTF8-VALID?` checks whether the raw bytes of a byte-string form valid UTF-8.
- Neither SUBR contains any knowledge of HTTP, HTML, MIME types, or website routes.

## Consequences

- Historical `OPEN` and `READSTRING` remain completely untouched in `mdl-racket`.
- Live edits to `www/*.html` take effect immediately on the next `GET`/`HEAD` request.
- Arbitrary bytes (`<!DOCTYPE html>`, `!`, entities, UTF-8, LF/CRLF, empty files) are preserved losslessly with exact `Content-Length`.
