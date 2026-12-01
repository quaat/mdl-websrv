# ADR-0005: Byte-Preserving Representation in MDL

## Context

In Phase I, `HTTP-BUILD-RESPONSE` computed `Content-Length` using MDL `<LENGTH .BODY>` (character count in Racket's Unicode strings), while `TCP-WRITE` encoded strings with `string->bytes/utf-8`. For multibyte UTF-8 text (e.g., `æ`, `ø`, `å`, `—`), `<LENGTH .BODY>` was smaller than the transmitted UTF-8 byte count, violating HTTP framing.

## Alternatives

1. Add a custom `UTF8-BYTE-LENGTH` SUBR and keep strings as decoded Unicode characters. (Breaks symmetry between `TCP-READ` which uses Latin-1, file reads, and `TCP-WRITE`, and requires special-casing every length calculation.)
2. Use a symmetrical **1-to-1 Latin-1 byte-to-character mapping** (`bytes->string/latin-1` on `TCP-READ` and `FILE-READ-BYTES`; `string->bytes/latin-1` on `TCP-WRITE`, rejecting characters `> 255`) so every MDL character code (`0..255`) represents exactly one raw wire/file byte.

## Decision

Choose Alternative 2. Every MDL `STRING` crossing the TCP or file boundary is a raw byte-string where `<LENGTH .S>` equals exact octet length, `<NTH .S I>` reads byte `I`, and `<STRING ...>` concatenates raw bytes without re-encoding or double-UTF-8 encoding. `TCP-WRITE` strictly rejects any character with code `> 255` instead of silently corrupting or UTF-8-re-encoding it.

## Consequences

- `<UNPARSE <LENGTH .BODY>>` in MDL computes the exact transmitted `Content-Length` using only native MDL primitives.
- UTF-8 HTML files, LF/CRLF sequences, `!`, and HTML entities pass through untouched without encoding conversion.
- An explicit generic validator (`BYTES-UTF8-VALID?` in H2) can check whether a file's raw bytes form valid UTF-8 before serving `charset=utf-8`.
