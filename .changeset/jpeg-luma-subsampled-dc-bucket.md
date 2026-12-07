---
'@germ-network/jxl-encoder-swift': patch
---

Fix JPEG recompression of JPEGs whose luma is the subsampled component (for example `cjpeg -sample 1x1,2x2,2x2`). At positions where luma codes no block, chroma AC contexts now take the DC bucket from luma at its own subsampled position, as libjxl does, instead of from DC 0. Such images with three or more DC buckets previously produced codestreams that decoders rejected.
