---
'@germ-network/jxl-encoder-swift': minor
---

Encoded output now declares 8-bit integer samples instead of float32, uses the small and fixed-aspect-ratio size forms, and writes all_default for a default colour encoding and image metadata, so the codestream header equals libjxl's. `ImageHeader.write` gains a `sampleFormat:` parameter (public `SampleFormat`, default `.uint8`), and sides up to 2^30 are accepted while areas above 2^40 are rejected.
