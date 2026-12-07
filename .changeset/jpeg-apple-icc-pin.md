---
'@germ-network/jxl-encoder-swift': patch
---

Three JPEG recompression changes:

- A bare XMP APP1 before a real one no longer drops the `xml` box: the box holds the first XMP payload, as cjxl writes it.
- `JXLEncoderApple.encode(data:)`, `encodeConcurrently(data:)` and the `ParallelRunner` overload now recompress a JPEG when `maxPixelSize` would leave it at full size (a non-positive cap, or one at least the long edge). The output is the same as with no cap.
- An A2B-only ICC profile with a PQ or HLG `cicp` that libjxl's `ApplyCICP` does not apply now recompresses. A PQ or HLG `cicp` that it applies, or one on a profile with a to-XYZ matrix (colorants, or a Gray `kTRC`), still falls back to pixel encoding, as libjxl detects it as HDR.
