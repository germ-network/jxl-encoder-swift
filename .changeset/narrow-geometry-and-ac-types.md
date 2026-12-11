---
'@germ-network/jxl-encoder-swift': minor
---

Narrow the remaining encoder-only types from `public` to `internal`: `Geometry`, `Rect`, `ImageDim`, `PlaneBuffer`, `PaddedStripe`, `ChannelPlanes`, `DistanceParams`, `ACTokenizer` and `ACContext`. Pass the distance straight to `Encoder` to encode; encoder output bytes are unchanged.
