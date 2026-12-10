---
'@germ-network/jxl-encoder-swift': minor
---

Narrow the encoder's low-level building blocks from `public` to `internal`: `BitWriter`, `EntropyCode`, `PrefixCode`, `ANSEncSymbolInfo`, `Token`, `UintCoder`, `packSigned(_:)`, `ImageHeader`, `SampleFormat`, `ChromaSubsampling`, `DCGroupEncoder`, `DCGroupData`, `ACGroupEncoder` and `JPEGBlockContextMap`, and the `JPEGTranscode.subsampling` property. Remove `BitWriter.write(token:code:)`. Use `Encoder` and `JPEGTranscode` to encode; encoder output bytes are unchanged.
