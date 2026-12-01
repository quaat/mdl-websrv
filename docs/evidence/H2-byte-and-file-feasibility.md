# Evidence — Gate H2: Byte Representation and File-Access Feasibility

- **Date:** 2026-12-01
- **`mdl-racket` HEAD:** `c75c232cd2d05177ac9605525158b89eb42295c4`
- **Racket:** `Welcome to Racket v9.3 [cs].`

## Native MDL File-Access Experiments ([tests/file_feasibility_test.rkt](../../tests/file_feasibility_test.rkt))

Verified experimentally against `mdl-racket`:
1. `OPEN "READ"` requires a static construction-time `mdl-read-only-file` allowlist with pinned `size` (`1..1048576`) and `sha256` hash; dynamic/unlisted files are rejected and 0-byte files are disallowed.
2. `READSTRING` interprets `!` as an escape prefix (`<!DOCTYPE html><p>Hi!</p>` reads as `<DOCTYPE html><p>Hi</p>`).
3. `READSTRING` rejects UTF-8 bytes (`> 127`) with `non-ASCII character (code ...) in channel input is not supported`.

## Modern Raw-File Extension ([src/host_ext.rkt](../../src/host_ext.rkt), [ADR-0007](../adr/ADR-0007-native-vs-modern-raw-file-access.md))

- `FILE-READ-BYTES (rel-name max-bytes)`: Rejects unsafe names, checks `lstat` (`file-or-directory-stat path #t`) to require `S_IFREG` (`#o100000`, rejecting symlinks, directories, FIFOs, and devices before opening), verifies file identity across open, and reads up to `max-bytes + 1` bytes into a lossless Latin-1 byte-string (`ADR-0005`).
- `BYTES-UTF8-VALID? (byte-str)`: Validates raw UTF-8 encoding (`T` or `#FALSE ()`).
- Verified round-trip preservation of `<!DOCTYPE html>`, literal `!`, HTML entities (`&amp;`, `&lt;`, `&copy;`), UTF-8 (`æ`, `ø`, `å`, `é`, `—`, `🚀`), LF & CRLF line endings, 0-byte empty files, exact `<LENGTH .S>` byte counts, missing/oversized files, escaping symlinks, directories, FIFOs (`mkfifo`), and invalid UTF-8 detection.

## Command & Output

```bash
make check
```

Exit code: `0`

```text
make[1]: Entering directory '/home/thomas/project/quaat/mdl-websrv'
raco test: (file "tests/tcp_bridge_test.rkt")
raco test: (file "tests/http_unit_test.rkt")
raco test: (file "tests/file_feasibility_test.rkt")
raco test: (file "tests/integration_test.rkt")
16 tests passed
make[1]: Leaving directory '/home/thomas/project/quaat/mdl-websrv'
```

## Gate Result: **PASS**
