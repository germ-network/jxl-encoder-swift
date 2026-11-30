---
'@germ-network/jxl-encoder-swift': minor
---

`Encoder.recompressJPEG` now returns libjxl's JPEG container, with a `jbrd` box and Exif and XMP in `brob` boxes, so a decoder can rebuild the original JPEG byte for byte. A JPEG whose reconstruction data cannot be expressed, including one with irregular ICC chunking, is declined (nil) for the pixel path, where it used to recompress as unprofiled.
