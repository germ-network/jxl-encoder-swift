---
'@germ-network/jxl-encoder-swift': minor
---

- Remove `DistanceParams.scaleDC`, which nothing read.
- Add `EncoderError.incompleteParallelRun`: `Encoder.encode(_:distance:runner:)` now throws it when a `ParallelRunner` returns with work left undone, instead of trapping or writing a short frame. This breaks exhaustive `switch` statements over `EncoderError`.
