---
'@germ-network/jxl-encoder-swift': minor
---

Recompress rotated JPEGs losslessly and declare their Exif orientation in the codestream header, matching `cjxl`:

- Remove `JXLEncoderApple.hasIdentityOrientation(_:)` and its orientation gate: `JXLEncoderApple.encode(data:)` (including `encodeConcurrently` and the `ParallelRunner` overload) now recompresses full-size JPEGs regardless of Exif orientation, so rotated full-size JPEGs are no longer bounded by `maxSourceBytes` (as upright ones already weren't; see `ignoresDecodeBudget`) rather than decoding through ImageIO.
- Code the source's first-Exif orientation (`1...8`, defaulting to `1`) in the image header from `Encoder.encodeJPEG(_:)` and `Encoder.recompressJPEG(_:maxCoefficientBytes:)`.
- Update `JPEGParser.exifOrientation(_:)` to follow libjxl's `InterpretExif` rules on the first pre-scan Exif APP1 segment without falling through to later APP1 segments.
- Matching `cjxl`, a source whose orientation only ImageIO recognises (a second Exif APP1, a `LONG` or out-of-range value, or XMP-only `tiff:Orientation`) recompresses as orientation `1` and can display differently from the source in ImageIO.
