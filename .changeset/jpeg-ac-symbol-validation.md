---
'@germ-network/jxl-encoder-swift': minor
---

Refuse sequential JPEGs whose AC symbols or DC values libjxl's reader refuses (EOB runs, AC categories of 12 or more, DC outside Int16). `JPEGParseError` gains `acCoefficientOutOfRange`, and `recompressJPEG` returns nil for such files so they take the pixel path.
