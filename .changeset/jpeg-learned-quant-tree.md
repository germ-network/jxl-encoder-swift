---
'@germ-network/jxl-encoder-swift': patch
---

JPEG recompression learns a modular tree for the quantization table and codes the table with the frame's global tree and entropy code, as libjxl does at effort 4, instead of as a standalone stream. Output bytes of `Encoder.encodeJPEG` and `Encoder.recompressJPEG` change; the public API is unchanged.
