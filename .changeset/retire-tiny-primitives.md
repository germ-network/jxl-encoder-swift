---
'@germ-network/jxl-encoder-swift': minor
---

Remove the libjxl-tiny primitives that no encode path reaches: `DCGroupEncoder.write(data:writer:)`, the `ACGroupEncoder.encodeJPEG` overload without chroma-from-luma data, the `ACGroupEncoder.tokenizeGroup` overload without a block context map, `ACTokenizer.writeBlock` and `ACContext.blockContext`. `ACGroupEncoder` now requires a block context map for every block. Output of `Encoder.encode` and `Encoder.encodeJPEG` is unchanged.
