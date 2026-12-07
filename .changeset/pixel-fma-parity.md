---
'@germ-network/jxl-encoder-swift': patch
---

Pixel-path codestreams match libjxl's byte for byte at more distances, including distances of 10 and above. The encoder now computes the CfL DC correction, the resampling downsampler's kernel sum and two quantizer roundings with a single fused multiply-add, as libjxl's arm64 build does; the ICC-profile LZ77 cost estimate and the JPEG tree learner's cost threshold follow the same rule. Output bytes change for some pixel encodes at both low and high distances.
