---
'@germ-network/jxl-encoder-swift': minor
---

Write libjxl's level 10 container for images past the level 5 limits, matching `cjxl` for pixel input and for JPEGs without Exif, XMP or JUMBF:

- `Encoder.encode(_:distance:)`, `encodeConcurrently(_:distance:)`, `encode(_:distance:runner:)` and `encodeJPEG(_:)` return the signature, `ftyp`, `jxll` (10) and one `jxlc` box holding the codestream when a side exceeds 2^18, the area exceeds 2^28 pixels or (for `encodeJPEG`) the ICC profile exceeds 4 MiB. Smaller images are still the bare codestream. `encodeJPEG` still writes no `jbrd` or metadata boxes; use `recompressJPEG` for those.
- Box headers use the 16-byte large form where libjxl does, so a large frame box no longer traps.
