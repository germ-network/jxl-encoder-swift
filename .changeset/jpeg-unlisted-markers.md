---
'@germ-network/jxl-encoder-swift': minor
---

Remove `JPEGParseError.losslessNotSupported`, `.differentialNotSupported`, `.arithmeticCodingNotSupported` and `.unsupportedFrameType(marker:)`. Like libjxl's reader, `JPEGParser` now treats the C3, C5–CF, DE and DF marker codes as inter-marker data, so `FF C8`, `FF DE` or `FF C5` bytes between segments no longer block recompression. A lossless, differential, arithmetic or hierarchical JPEG now throws `.missingFrameHeader`, and cjxl refuses it too.
