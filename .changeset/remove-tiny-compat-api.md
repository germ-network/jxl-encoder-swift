---
'@germ-network/jxl-encoder-swift': minor
---

Remove the public `PlaneBuffer.copyAndPad(source:sourceWidth:channels:rect:)`, narrow `TransferFunction` from `public` to `internal`, and remove the `transferFunction:` parameter from the public `Encoder.encode(_:distance:)`, `Encoder.encodeConcurrently`, the runner overload of `Encoder.encode` and `ImageHeader.write(width:height:xybEncoded:sampleFormat:to:)`. The encoder always signals sRGB; callers passing `transferFunction:` must drop the argument. Encoder output bytes for the default call are unchanged.
