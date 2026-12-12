# @germ-network/jxl-encoder-swift

## 0.6.0

### Minor Changes

- [#92](https://github.com/germ-network/jxl-encoder-swift/pull/92) [`666a9c2`](https://github.com/germ-network/jxl-encoder-swift/commit/666a9c29c3fa6544fada2f65c968c3b3ab2fd879) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Recompress rotated JPEGs losslessly and declare their Exif orientation in the codestream header, matching `cjxl`:

  - Remove `JXLEncoderApple.hasIdentityOrientation(_:)` and its orientation gate: `JXLEncoderApple.encode(data:)` (including `encodeConcurrently` and the `ParallelRunner` overload) now recompresses full-size JPEGs regardless of Exif orientation, so rotated full-size JPEGs, like upright ones, skip the ImageIO decode and are not bounded by `maxSourceBytes` (see `ignoresDecodeBudget`).
  - Code the source's first-Exif orientation (`1...8`, defaulting to `1`) in the image header from `Encoder.encodeJPEG(_:)` and `Encoder.recompressJPEG(_:maxCoefficientBytes:)`.
  - Update `JPEGParser.exifOrientation(_:)` to follow libjxl's `InterpretExif` rules on the first pre-scan Exif APP1 segment without falling through to later APP1 segments.
  - Matching `cjxl`, a source whose orientation only ImageIO recognises (a second Exif APP1, a `LONG` or out-of-range value, or XMP-only `tiff:Orientation`) recompresses as orientation `1` and can display differently from the source in ImageIO.

- [#98](https://github.com/germ-network/jxl-encoder-swift/pull/98) [`e218033`](https://github.com/germ-network/jxl-encoder-swift/commit/e218033927793fe562941a2479e9c12026f92f2a) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove `JPEGParseError.losslessNotSupported`, `.differentialNotSupported`, `.arithmeticCodingNotSupported` and `.unsupportedFrameType(marker:)`. Like libjxl's reader, `JPEGParser` now treats the C3, C5–CF, DE and DF marker codes as inter-marker data, so `FF C8`, `FF DE` or `FF C5` bytes between segments no longer block recompression. A lossless, differential or arithmetic JPEG now throws `.missingFrameHeader`, and cjxl refuses it too.

- [#93](https://github.com/germ-network/jxl-encoder-swift/pull/93) [`17a0885`](https://github.com/germ-network/jxl-encoder-swift/commit/17a08856eb5395374ec91d543d6adcb050aa0ce7) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Write libjxl's level 10 container for images past the level 5 limits, matching `cjxl` for pixel input and for JPEGs without Exif, XMP or JUMBF:

  - `Encoder.encode(_:distance:)`, `encodeConcurrently(_:distance:)`, `encode(_:distance:runner:)` and `encodeJPEG(_:)` return the signature, `ftyp`, `jxll` (10) and one `jxlc` box holding the codestream when a side exceeds 2^18, the area exceeds 2^28 pixels or (for `encodeJPEG`) the ICC profile exceeds 4 MiB. Smaller images are still the bare codestream. `encodeJPEG` still writes no `jbrd` or metadata boxes; use `recompressJPEG` for those.
  - Box headers use the 16-byte large form where libjxl does, so a large frame box no longer traps.

- [#107](https://github.com/germ-network/jxl-encoder-swift/pull/107) [`0db0133`](https://github.com/germ-network/jxl-encoder-swift/commit/0db01332382e404a52f8baa8feb278fea1dbea60) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Narrow the remaining encoder-only types from `public` to `internal`: `Geometry`, `Rect`, `ImageDim`, `PlaneBuffer`, `PaddedStripe`, `ChannelPlanes`, `DistanceParams`, `ACTokenizer` and `ACContext`. Pass the distance straight to `Encoder` to encode; encoder output bytes are unchanged.

- [#104](https://github.com/germ-network/jxl-encoder-swift/pull/104) [`7dcf3d3`](https://github.com/germ-network/jxl-encoder-swift/commit/7dcf3d334fc7711acd3ed19322c44de40e31f8ce) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Narrow the encoder's low-level building blocks from `public` to `internal`: `BitWriter`, `EntropyCode`, `PrefixCode`, `ANSEncSymbolInfo`, `Token`, `UintCoder`, `packSigned(_:)`, `ImageHeader`, `SampleFormat`, `ChromaSubsampling`, `DCGroupEncoder`, `DCGroupData`, `ACGroupEncoder` and `JPEGBlockContextMap`, and the `JPEGTranscode.subsampling` property. Remove `BitWriter.write(token:code:)`. Use `Encoder` and `JPEGTranscode` to encode; encoder output bytes are unchanged.

- [#90](https://github.com/germ-network/jxl-encoder-swift/pull/90) [`6758690`](https://github.com/germ-network/jxl-encoder-swift/commit/6758690e0208647a43d235781bdfe5ccb4145f85) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove the public `ACContext.numAcStrategyCodes`, which nothing read. Encoder output bytes are unchanged.

- [#99](https://github.com/germ-network/jxl-encoder-swift/pull/99) [`dddab3a`](https://github.com/germ-network/jxl-encoder-swift/commit/dddab3a582eb12acdad95ffaacc986c17115f3e7) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - - Remove `DistanceParams.scaleDC`, which nothing read.

  - Add `EncoderError.incompleteParallelRun`: `Encoder.encode(_:distance:runner:)` now throws it when a `ParallelRunner` returns with work left undone, instead of trapping or writing a short frame. This breaks exhaustive `switch` statements over `EncoderError`.

- [#79](https://github.com/germ-network/jxl-encoder-swift/pull/79) [`bef29a4`](https://github.com/germ-network/jxl-encoder-swift/commit/bef29a46e05488444bbca0db0d589a1a92eb6ea4) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove the static entropy code tables (`StaticEntropyCodes`, `EntropyCode.staticDC`, and `EntropyCode.staticAC`), narrow `SectionWriter` and `ACTokenizer.writeBlockAdaptive` from `public` to `internal`, and remove the `ansInfoTables:` parameter from the public `EntropyCode.init(contextMap:prefixCodes:originalContextMap:)` initializer. Encoder output bytes are unchanged.

- [#84](https://github.com/germ-network/jxl-encoder-swift/pull/84) [`6a43c2d`](https://github.com/germ-network/jxl-encoder-swift/commit/6a43c2db5062b0f92b44f52f514cd80389303962) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove the public `PlaneBuffer.copyAndPad(source:sourceWidth:channels:rect:)`, narrow `TransferFunction` from `public` to `internal`, and remove the `transferFunction:` parameter from the public `Encoder.encode(_:distance:)`, `Encoder.encodeConcurrently`, the runner overload of `Encoder.encode` and `ImageHeader.write(width:height:xybEncoded:sampleFormat:to:)`. The encoder always signals sRGB; callers passing `transferFunction:` must drop the argument. Encoder output bytes for the default call are unchanged.

- [#103](https://github.com/germ-network/jxl-encoder-swift/pull/103) [`f70e4d0`](https://github.com/germ-network/jxl-encoder-swift/commit/f70e4d02e5d7ed587bce795278d098c33a96c652) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove the public `ACContext.numBlockCategories`, `ACContext.totalCount` and `ACContext.zeroDensityLimit`, and make `numCategories:` a required argument of `ACContext.zeroDensityContextsOffset(blockContext:numCategories:)` and `ACContext.nonZeroContext(nonZeros:blockContext:numCategories:)`; callers that omitted it must pass it. Encoder output bytes are unchanged.

### Patch Changes

- [#76](https://github.com/germ-network/jxl-encoder-swift/pull/76) [`ea5f49c`](https://github.com/germ-network/jxl-encoder-swift/commit/ea5f49c4bfccd67e2a669173c7c42b824d7a19a5) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - JPEG recompression carries an embedded ICC profile whenever libjxl's encoder accepts it: v2 to v4 matrix/TRC profiles with parametric or sampled curves, Gray profiles, cicp profiles and profiles with A2B lookup tables (mft1, mft2, mAB), on any component count. The header colour space follows the profile. A profile libjxl detects as PQ or HLG, from a cicp tag it applies or from the profile's tone curves, still falls back to pixel encoding, as does a profile with a malformed lookup-table tag or primaries libjxl cannot store.

- [#101](https://github.com/germ-network/jxl-encoder-swift/pull/101) [`dae56f8`](https://github.com/germ-network/jxl-encoder-swift/commit/dae56f84e3cb5ef5716c57e19509ec0b2158bc1d) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - JPEG recompression declines an ICC profile whose white point or a primary rounds to zero millionths, as libjxl does when it stores the colour encoding. Such a JPEG now falls back to pixel encoding.

- [#98](https://github.com/germ-network/jxl-encoder-swift/pull/98) [`e218033`](https://github.com/germ-network/jxl-encoder-swift/commit/e218033927793fe562941a2479e9c12026f92f2a) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Three JPEG recompression changes:

  - A bare XMP APP1 before a real one no longer drops the `xml` box: the box holds the first XMP payload, as cjxl writes it.
  - `JXLEncoderApple.encode(data:)`, `encodeConcurrently(data:)` and the `ParallelRunner` overload now recompress a JPEG when `maxPixelSize` would leave it at full size (a non-positive cap, or one at least the long edge). The output is the same as with no cap.
  - An A2B-only ICC profile with a PQ or HLG `cicp` that libjxl's `ApplyCICP` does not apply now recompresses. A PQ or HLG `cicp` that it applies, or one on a profile with a to-XYZ matrix (colorants, or a Gray `kTRC`), still falls back to pixel encoding, as libjxl detects it as HDR.

- [#101](https://github.com/germ-network/jxl-encoder-swift/pull/101) [`dae56f8`](https://github.com/germ-network/jxl-encoder-swift/commit/dae56f84e3cb5ef5716c57e19509ec0b2158bc1d) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - JPEG recompression learns a modular tree for the quantization table and codes the table with the frame's global tree and entropy code, as libjxl does at effort 4, instead of as a standalone stream. Output bytes of `Encoder.encodeJPEG` and `Encoder.recompressJPEG` change; the public API is unchanged.

- [#95](https://github.com/germ-network/jxl-encoder-swift/pull/95) [`6a48731`](https://github.com/germ-network/jxl-encoder-swift/commit/6a4873164f5f25282620fa1c098fdce7bea9916b) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Fix JPEG recompression of JPEGs whose luma is the subsampled component (for example `cjpeg -sample 1x1,2x2,2x2`). At positions where luma codes no block, chroma AC contexts now take the DC bucket from luma at its own subsampled position, as libjxl does, instead of from DC 0. Such images with three or more DC buckets previously produced codestreams that decoders rejected.

- [#78](https://github.com/germ-network/jxl-encoder-swift/pull/78) [`79d42ac`](https://github.com/germ-network/jxl-encoder-swift/commit/79d42ac6a6c11600ac40a7cefcc883cc33b7d6a0) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - One-shot (non-streaming) frames now code AC with `log_alpha_size` 7, matching libjxl at effort 4. Output bytes of `Encoder.encode` and JPEG recompression change; the public API is unchanged.

- [#100](https://github.com/germ-network/jxl-encoder-swift/pull/100) [`133f46f`](https://github.com/germ-network/jxl-encoder-swift/commit/133f46fc087c7b8fbf36794f37a70c446b50ec4b) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Pixel-path codestreams match libjxl's byte for byte at more distances, including distances of 10 and above. The encoder now computes the CfL DC correction, the resampling downsampler's kernel sum and two quantizer roundings with a single fused multiply-add, as libjxl's arm64 build does; the ICC-profile LZ77 cost estimate and the JPEG tree learner's cost threshold follow the same rule. Output bytes change for some pixel encodes at both low and high distances.

## 0.5.0

### Minor Changes

- [#74](https://github.com/germ-network/jxl-encoder-swift/pull/74) [`2c9a466`](https://github.com/germ-network/jxl-encoder-swift/commit/2c9a466d79928f9ec991a5649c7556e72aa63a20) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Encoded output now declares 8-bit integer samples instead of float32, uses the small and fixed-aspect-ratio size forms, and writes all_default for a default colour encoding and image metadata, so the codestream header equals libjxl's. `ImageHeader.write` gains a `sampleFormat:` parameter (public `SampleFormat`, default `.uint8`), and sides up to 2^30 are accepted while areas above 2^40 are rejected.

- [#65](https://github.com/germ-network/jxl-encoder-swift/pull/65) [`2ff9cea`](https://github.com/germ-network/jxl-encoder-swift/commit/2ff9ceab2648ee312068f251d34b82904fe1d280) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Recompress JPEGs carrying an SDR ICC v4 display RGB matrix profile, coding the exact profile into the JPEG XL header. Adds the public `ICCProfile` and `JPEGTranscode.iccProfile`, and `EncoderError.unsupportedICCProfile`, thrown by `encodeJPEG` for a profile libjxl's ICC reader would reject.

- [#68](https://github.com/germ-network/jxl-encoder-swift/pull/68) [`a551320`](https://github.com/germ-network/jxl-encoder-swift/commit/a55132008dce7ac9b6d6bc752d773648d52de01b) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Refuse sequential JPEGs whose AC symbols or DC values libjxl's reader refuses (EOB runs, AC categories of 12 or more, DC outside Int16). `JPEGParseError` gains `acCoefficientOutOfRange`, and `recompressJPEG` returns nil for such files so they take the pixel path.

- [#71](https://github.com/germ-network/jxl-encoder-swift/pull/71) [`8d4e73a`](https://github.com/germ-network/jxl-encoder-swift/commit/8d4e73af1d4847e6dd606279c2900fe6ee11facf) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - `Encoder.recompressJPEG` now returns libjxl's JPEG container, with a `jbrd` box and Exif and XMP in `brob` boxes, so a decoder can rebuild the original JPEG byte for byte. A JPEG whose reconstruction data cannot be expressed, including one with irregular ICC chunking, is declined (nil) for the pixel path, where it used to recompress as unprofiled.

- [#67](https://github.com/germ-network/jxl-encoder-swift/pull/67) [`5e34ebb`](https://github.com/germ-network/jxl-encoder-swift/commit/5e34ebb43c9f4915fb26edc9093d650411305bc4) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove the `optimizeCodes` parameter from `Encoder.encode`, `Encoder.encodeConcurrently`, the runner-based `Encoder.encode` and `Encoder.encodeJPEG`. Every encode builds per-image entropy codes, coefficient orders and block context maps, as libjxl does at every effort. Callers passing `optimizeCodes: false` must drop the argument; output for callers using the default is unchanged.

- [#73](https://github.com/germ-network/jxl-encoder-swift/pull/73) [`bb7abdd`](https://github.com/germ-network/jxl-encoder-swift/commit/bb7abdd79431c1f3c004aa647667d54d32493695) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Remove the libjxl-tiny primitives that no encode path reaches: `DCGroupEncoder.write(data:writer:)`, the `ACGroupEncoder.encodeJPEG` overload without chroma-from-luma data, the `ACGroupEncoder.tokenizeGroup` overload without a block context map, `ACTokenizer.writeBlock` and `ACContext.blockContext`. `ACGroupEncoder` now requires a block context map for every block. Output of `Encoder.encode` and `Encoder.encodeJPEG` is unchanged.

### Patch Changes

- [#59](https://github.com/germ-network/jxl-encoder-swift/pull/59) [`8af5f13`](https://github.com/germ-network/jxl-encoder-swift/commit/8af5f130f5c6cef256568aa35716037c18b8505c) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Signal unprofiled single-component JPEG recompressions as grayscale sRGB while preserving their YCbCr coefficient path.

- [#75](https://github.com/germ-network/jxl-encoder-swift/pull/75) [`8f083d8`](https://github.com/germ-network/jxl-encoder-swift/commit/8f083d8c68844b8a74b4284021adcf6c6964e739) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - `Encoder.encode` output bytes change to match libjxl: DCT8 quant matrices are computed from libjxl's quant weights, the inverse AC quantizer follows its float order, and 8-bit sRGB input is linearized with its sRGB transfer function. This removes the residual ±1 AC coefficient differences from libjxl. The public API is unchanged.

- [#60](https://github.com/germ-network/jxl-encoder-swift/pull/60) [`69df2b3`](https://github.com/germ-network/jxl-encoder-swift/commit/69df2b3e50226363a659d1cb69b8d7e4f65cce9e) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Give each DC group its own AC histogram set when a frame has more than eight AC groups, matching libjxl's streaming layout.

- [#57](https://github.com/germ-network/jxl-encoder-swift/pull/57) [`fe753ba`](https://github.com/germ-network/jxl-encoder-swift/commit/fe753ba29e26d2421614f7c34d658ae0ce0bdb1d) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Recompress recognized unprofiled 4:4:4 RGB JPEGs from their quantized coefficients while signaling RGB meaning and the source decoder's integer DC offset.

  The offset can leave a fractional source-unit difference in decoded pixels when q00 does not divide 1024, while the original JPEG coefficients remain exactly recoverable.

## 0.4.1

### Patch Changes

- [#53](https://github.com/germ-network/jxl-encoder-swift/pull/53) [`b8163a9`](https://github.com/germ-network/jxl-encoder-swift/commit/b8163a972f337ad91cec42ba8fb3d4f5d9d181ac) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Normalize positive pixel distances below the selected libjxl minimum of 0.05 and document the accepted Swift distance surface.

- [#55](https://github.com/germ-network/jxl-encoder-swift/pull/55) [`cc36ce8`](https://github.com/germ-network/jxl-encoder-swift/commit/cc36ce8d4928120b2b2b9f99a76f45dd50d5a7de) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Apply the default JPEG 4:4:4 chroma-from-luma transform while preserving source coefficients.

- [#56](https://github.com/germ-network/jxl-encoder-swift/pull/56) [`cbb8a9e`](https://github.com/germ-network/jxl-encoder-swift/commit/cbb8a9e9ebb334a0758186537f4b9017df66e4da) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Add synchronous pixel encoding with bounded worker scheduling through the optional Dispatch product. Runner APIs require iOS 18 or macOS 15; existing serial and async calls remain available, and eligible JPEG recompression stays serial.

## 0.4.0

### Minor Changes

- Expand baseline JPEG ingestion to support disjoint sequential scans, scan-local restart state, and persistent padded coefficient planes.

### Compatibility

- Added `JPEGParseError.duplicateComponentIdentifier` and `.duplicateRestartInterval` cases can require downstream exhaustive switches to be updated.
- `JPEGComponent.quantTableIndex` indexes the component's bound values in `JPEGImage.quantTables`; it can exceed 3 after table redefinitions and should not be treated as the original JPEG destination identifier.
- Quantization-table redefinitions bind at each component's scan, following JPEG T.81 active-table semantics. This deliberately differs from the pinned libjxl reader's first-definition binding; see [the source and standard evidence](https://github.com/germ-network/jxl-encoder-swift/blob/v0.4.0/Reference/jpeg-quantization-binding.md).
- Grayscale coefficient storage uses padded block strides. Grayscale sampling factors 3 and 4 now decline coefficient recompression: `Encoder.recompressJPEG(_:)` returns nil, while the Apple encoder falls back to decoding pixels and applies its pixel-path budget.
- Newly accepted sequential JPEGs can take coefficient recompression instead of pixel encoding. Encoded output can change across both JPEG and pixel paths.

### Patch Changes

- Serialize VarDCT Gaborish and EPF fields independently, with pixel and JPEG header verification against the selected effort-4 configuration.

- [#51](https://github.com/germ-network/jxl-encoder-swift/pull/51) [`03b45d5`](https://github.com/germ-network/jxl-encoder-swift/commit/03b45d50f6eba893c24a1e83d84e072b7fd59333) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Bound generated GitHub release notes and make release creation recoverable after tag publication.

- [#45](https://github.com/germ-network/jxl-encoder-swift/pull/45) [`ba09a4b`](https://github.com/germ-network/jxl-encoder-swift/commit/ba09a4b12a8baf3de5f2529f0f8ce7fb4bef25f8) Thanks [@germ-mark](https://github.com/germ-mark)! - Match pinned libjxl e4 coefficient-order sampling and permutation entropy coding.

- [#41](https://github.com/germ-network/jxl-encoder-swift/pull/41) [`f00b64d`](https://github.com/germ-network/jxl-encoder-swift/commit/f00b64d62409dd12014a5fefd56807634e6ea434) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Fall back to pixel encoding when a JPEG's RGB or ICC color interpretation cannot be preserved by coefficient recompression.

- [#46](https://github.com/germ-network/jxl-encoder-swift/pull/46) [`d98298a`](https://github.com/germ-network/jxl-encoder-swift/commit/d98298a471718f22742f2a2731b23f5d8b79ab68) Thanks [@germ-mark](https://github.com/germ-mark)! - Automatically resample high-distance pixel encodes on a globally prepared XYB grid.

- [#27](https://github.com/germ-network/jxl-encoder-swift/pull/27) [`34b5b9e`](https://github.com/germ-network/jxl-encoder-swift/commit/34b5b9ed11e2c6550f0620f34fafef6727b1072e) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Preserve unsigned DC histogram bucket mapping when recompressing baseline JPEGs.

- [#28](https://github.com/germ-network/jxl-encoder-swift/pull/28) [`ef52773`](https://github.com/germ-network/jxl-encoder-swift/commit/ef527730ea5d15e690a71030ff596d11d4c731e1) Thanks [@germ-mark](https://github.com/germ-mark)! - Use the first JXL channel's transposed quantization table for JPEG block context thresholds.

- [#33](https://github.com/germ-network/jxl-encoder-swift/pull/33) [`675c6df`](https://github.com/germ-network/jxl-encoder-swift/commit/675c6df23f30928ef2690aa8d5abc2d1e34de6eb) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Use libjxl's context-map entropy policy for all production context maps.

- [#40](https://github.com/germ-network/jxl-encoder-swift/pull/40) [`659ea26`](https://github.com/germ-network/jxl-encoder-swift/commit/659ea268367958e31cbe3685bdbb98f4a84bd78c) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Reject non-finite distances before quantizer arithmetic.

- [#48](https://github.com/germ-network/jxl-encoder-swift/pull/48) [`94f1b26`](https://github.com/germ-network/jxl-encoder-swift/commit/94f1b266c70b8c5836f62985f68175d241ffbadc) Thanks [@germ-mark](https://github.com/germ-mark)! - Preserve source quantizer arithmetic order and safe serialization across all positive finite distances.

- [#44](https://github.com/germ-network/jxl-encoder-swift/pull/44) [`780ed8b`](https://github.com/germ-network/jxl-encoder-swift/commit/780ed8bb4d9336b5ea3ad8ed9475fb8671787592) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Build JPEG Huffman lookup tables from source and enforce exact entropy boundaries.

- [#37](https://github.com/germ-network/jxl-encoder-swift/pull/37) [`99938ad`](https://github.com/germ-network/jxl-encoder-swift/commit/99938ad61f4d5b0dc6f77f5a89815a9059b626d2) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Use native scalar Float arithmetic for pixel DC quantization.

- [#39](https://github.com/germ-network/jxl-encoder-swift/pull/39) [`e1dca6f`](https://github.com/germ-network/jxl-encoder-swift/commit/e1dca6f022e63332f895c8c10f4c08195de18fd6) Thanks [@germ-mark](https://github.com/germ-mark)! - Preserve InitialQuantDC's reciprocal-times-distance formula while measuring QuantDC with native Swift Float.pow.

- [#30](https://github.com/germ-network/jxl-encoder-swift/pull/30) [`118af57`](https://github.com/germ-network/jxl-encoder-swift/commit/118af57cb1fa6c2dfb48ef1b69c5ddaa3702a592) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Translate e4 X matrix-scale selection and channel-specific DCT8 AC dead zones to match libjxl.

- [#33](https://github.com/germ-network/jxl-encoder-swift/pull/33) [`f3e1fe7`](https://github.com/germ-network/jxl-encoder-swift/commit/f3e1fe796db578492c6a97ba72f7a509231f6789) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Preserve source-selected EPF sharpness in serialized DC metadata for JPEG and pixel encodes.

- [#43](https://github.com/germ-network/jxl-encoder-swift/pull/43) [`cad0117`](https://github.com/germ-network/jxl-encoder-swift/commit/cad0117a836a88ce9dc05d622ab888edeee84a85) Thanks [@germ-mark](https://github.com/germ-mark)! - Translate selected libjxl effort-4 modular DC preparation, folded chroma-from-luma, prediction, context trees, and per-stream entropy coding.

- [#52](https://github.com/germ-network/jxl-encoder-swift/pull/52) [`acba207`](https://github.com/germ-network/jxl-encoder-swift/commit/acba207bfc364fe3278b656f7fa0549fe81de6f2) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Decode disjoint sequential JPEG scans into padded persistent coefficient planes, bind DQT redefinitions at each scan, apply scan-local restart and entropy state, and preserve grayscale sampling fallback.

  Newly accepted multi-scan inputs can produce different JPEG XL output; resolved `quantTableIndex` values can exceed 3, and added public `JPEGParseError` cases can require downstream exhaustive switches to be updated.

- [#30](https://github.com/germ-network/jxl-encoder-swift/pull/30) [`7aee1ae`](https://github.com/germ-network/jxl-encoder-swift/commit/7aee1ae1ae399d593b855e23a32a46911286c3a1) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Match pinned libjxl e4 clustering costs and original-context coder selection.

- [#33](https://github.com/germ-network/jxl-encoder-swift/pull/33) [`502e162`](https://github.com/germ-network/jxl-encoder-swift/commit/502e16263773edda8ada5479013fcf8ecefd2f18) Thanks [@germ-mark-llm](https://github.com/germ-mark-llm)! - Model pixel block contexts from each frame's quant fields and use them for optimized AC tokenization and frame metadata.

## 0.3.0

### Minor Changes

- [#13](https://github.com/germ-network/jxl-encoder-swift/pull/13) [`e535e37`](https://github.com/germ-network/jxl-encoder-swift/commit/e535e37cb171a26d592e540b70e498be7bc50422) Thanks [@germ-mark](https://github.com/germ-mark)! - Expose the pieces a portable caller needs to own the input policy itself.

  - `JPEGParser.exifOrientation(_:)` reads a JPEG's EXIF orientation without decoding it.
  - `Encoder.recompressJPEG(_:)` is the coefficient-domain fast path, portable: nil for a non-JPEG or a layout the parser declines. Its output declares no orientation, so gating a rotated source is the caller's job. `JXLEncoderApple` now calls it after checking both the EXIF orientation and ImageIO's.
  - `JXLSignature.matches(_:)` recognises the bare codestream and the ISOBMFF container.
  - `JXLEncoderApple.decode(data:maxPixelSize:alphaPolicy:maxSourceBytes:)` returns the oriented, downscaled, budget-checked sRGB `ImageBuffer` that `encode(data:)` encodes, and `JXLEncoderApple.imageBuffer(from:alphaPolicy:)` converts a `CGImage`. `JXLEncoderApple.hasIdentityOrientation(_:)` is public, so a caller can apply the same ImageIO gate. `encode(data:)` output is unchanged, except that a JPEG whose EXIF declares a rotation ImageIO does not report now takes the pixel path instead of recompressing.

## 0.2.1

### Patch Changes

- [#11](https://github.com/germ-network/jxl-encoder-swift/pull/11) [`1cbd2fa`](https://github.com/germ-network/jxl-encoder-swift/commit/1cbd2fa9fba28cf0ac7cf780fdcd5b71d0f33dc8) Thanks [@germ-mark](https://github.com/germ-mark)! - Bake EXIF orientation on the JPEG recompression path.

  `encode(data:)` re-coded a JPEG from its coefficients when no `maxPixelSize` was
  given, a path that never read EXIF orientation — so a rotated source encoded
  unrotated at full size while its thumbnail (decoded through the
  transform-applying pixel path) baked upright. The two disagreed. The
  coefficient-domain fast path now declines a non-identity EXIF orientation and
  falls through to the pixel path, which bakes it, honouring the contract: EXIF
  orientation baked into pixels, no orientation metadata in the output.

  Behaviour change: a large (>~14 MP) JPEG carrying a non-identity orientation now
  takes the pixel path at full size and is subject to `maxSourceBytes`, so it can
  be refused where it previously recompressed regardless of size. Upright JPEGs
  are unaffected and still recompress.

## 0.2.0

### Minor Changes

- [#8](https://github.com/germ-network/jxl-encoder-swift/pull/8) [`fed585e`](https://github.com/germ-network/jxl-encoder-swift/commit/fed585e34106ccee0f969b19c54b1a3cd41eb3c9) Thanks [@germ-mark](https://github.com/germ-mark)! - Retargeted the encoder to match `cjxl -e 4` exactly, replacing the prior goal
  of byte-identity with `libjxl-tiny`.

  - Ported ANS entropy coding and DCT8 coefficient reordering, and cluster the
    full context space instead of `libjxl-tiny`'s eight-bucket ceiling.
  - Replaced `libjxl-tiny`'s adaptive quantization field — never run by `cjxl`
    at this speed tier — with the uniform field and calibration constants full
    `libjxl` actually uses there. `AdaptiveQuant`/`AdaptiveQuantTile` are
    deleted; nothing in the port computes an adaptive quant field anymore.
  - Verified, not assumed, that the pixel path's chroma-from-luma output
    already matches `cjxl -e 4`'s own default correlation map — `libjxl-tiny`'s
    dropped-CfL literals happen to equal full `libjxl`'s default, which this
    release makes an explicit, tested invariant rather than a coincidence
    nobody checked.

  Measured against the actual `cjxl -e 4` binary (not `libjxl-tiny`, and not a
  higher-effort `cjxl` run): on five real photographs, pixel-path output now
  lands within 0.4–2.8% of `-e 4`'s size and within 0.7 ssimulacra2 points of
  its quality, down from a 4.9–8.2 point gap against that same `-e 4` target
  before this release (the port's older, larger-sounding 3.5–8.0 point figure
  was against `-e 7`, a different and stricter comparison, not `-e 4`). JPEG
  recompression lands within 6.7–7.3% of `-e 4`'s size, down from roughly
  18–19%.

## 0.1.0

### Minor Changes

- [`55fc9c3`](https://github.com/germ-network/jxl-encoder-swift/commit/55fc9c3e8b6d194fd28bdd0a88c947dbb53efc0c) Thanks [@germ-mark](https://github.com/germ-mark)! - First tagged release.

  A lossy JPEG XL encoder in pure Swift — no `Unsafe*`, no C or C++ — ported from
  libjxl-tiny. Apple platforms decode JPEG XL but ship no encoder, so this fills
  that gap for callers that cannot take on libjxl's size or its unsafe code.

  - `JXLEncoder`, the portable core, is Swift stdlib only; Linux CI keeps it that
    way so an Android shim can consume it unchanged.
  - `JXLEncoderApple` decodes any ImageIO-supported input, caps thumbnails by
    longest edge, and applies an alpha policy.
  - JPEG input takes a coefficient-domain recompression path, so re-encoding a
    JPEG carries no generation of loss. Anything the parser declines — progressive,
    arithmetic-coded, 4:1:1 — falls back to the pixel path.
  - Whole-file output is byte-identical to `cjxl_tiny -d 1.0` across the test
    corpus, which is what the port is gated on.
