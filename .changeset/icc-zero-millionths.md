---
'@germ-network/jxl-encoder-swift': patch
---

JPEG recompression declines an ICC profile whose white point or a primary rounds to zero millionths, as libjxl does when it stores the colour encoding. Such a JPEG now falls back to pixel encoding.
