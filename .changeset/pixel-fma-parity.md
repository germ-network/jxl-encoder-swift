---
'@germ-network/jxl-encoder-swift': patch
---

Pixel-path codestreams match libjxl's byte for byte at more distances, including distances of 10 and above. The encoder now rounds the CfL DC correction, the resampling downsampler's kernel sum, and a few quantizer and LZ77 expressions with a single fused multiply-add, as libjxl's arm64 build does. Output bytes change for some pixel encodes at distances above 1.
