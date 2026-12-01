---
'@germ-network/jxl-encoder-swift': patch
---

One-shot (non-streaming) frames now code AC with `log_alpha_size` 7, matching libjxl at effort 4. Output bytes of `Encoder.encode` and JPEG recompression change; the public API is unchanged.
