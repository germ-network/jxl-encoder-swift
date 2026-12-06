# Notices

`jxl-encoder-swift` is a derivative work of
[libjxl](https://github.com/libjxl/libjxl) (v0.12.0, commit `a7a9c787`),
BSD-3-Clause, from the JPEG XL Project. See [LICENSE](LICENSE), which carries
this project's copyright line and the JPEG XL Project Authors'.

The encoder began as a port of
[libjxl-tiny](https://github.com/libjxl/libjxl-tiny), the same project's
simplified reference encoder under the same BSD-3-Clause licence.

Ownership is not partitioned by file. The encoder matches one exact
configuration of `libjxl` (`cjxl -e 4`), with each module following that
reference's own constants and behavior.

## What is derived from libjxl

**Transliterated modules.** Most of `Sources/JXLEncoder/` is a direct port.
Each file's header names the `libjxl` file it follows; the module list below
gives the same sources (paths under `lib/jxl/`).

Entropy coding and bit-level output: `ACContext` (`ac_context.h`) ·
`ACTokenizer` (`enc_entropy_coder.cc`'s `TokenizeCoefficients`) ·
`ANSCoder` (`ans_common.cc`, `enc_ans.h`/`.cc`) · `ANSHistogramWriter`
(`enc_ans.cc`'s `ANSEncodingHistogram::Encode`) · `ANSTokenWriter`
(`enc_ans.cc`'s `WriteTokens` ANS branch) · `BitWriter` (`enc_bit_writer.cc`) ·
`EntropyCode` (`enc_ans.cc`'s `WriteTokens`) · `EntropyCodeWriter`
(`enc_context_map.cc`'s `EncodeContextMap`, `enc_ans.cc`'s
`BuildAndEncodeHistograms`) · `HistogramCluster` (`enc_cluster.cc`'s
`ClusterHistograms`) · `HuffmanTree` (`enc_huffman_tree.cc`) ·
`PrefixCodeWriter` (`enc_huffman.cc`'s `StoreHuffmanTree` and
`BuildAndStoreHuffmanTree`, `enc_huffman_tree.cc`'s `WriteHuffmanTree`) · `Token` (`dec_ans.h`'s
`HybridUintConfig::Encode`, `pack_signed.h`'s `PackSigned`) · `CoeffOrder`
(`enc_coeff_order.cc`/`coeff_order.cc`) · `Float16Coder` (`enc_fields.cc`'s
`F16Coder::Write`)

Transform, quantization and frame structure: `ACGroupEncoder`
(`enc_group.cc`'s `ComputeCoefficients`) · `DCT` (`dct-inl.h`'s
`ComputeScaledDCT`) · `DistanceParams` (`quantizer.cc`'s
`Quantizer::ComputeGlobalScaleAndQuant`, `enc_adaptive_quantization.cc`'s
`InitialQuantDC`) · `Encoder` (`enc_frame.cc`'s `EncodeFrame`, `encode.cc`'s
`ProcessOneEnqueuedInput`) · `FrameAssembly` (`enc_frame.cc`'s `MakeFrameHeader`
and `EncodeGlobalACInfo`, `enc_toc.cc`'s `WriteTocSizes`) ·
`ImageHeader` (`enc_fields.cc`'s `WriteCodestreamHeaders`) · `Quantizer`
(`enc_group.cc`'s `QuantizeBlockAC`) · `QuantizeRoundtrip`
(`quantizer-inl.h`'s `AdjustQuantBias`, `enc_group.cc`'s
`QuantizeRoundtripYBlockAC`) · `XYB` (`enc_xyb.cc`) · `QuantMatrices`
(`quant_weights.cc`'s `GetQuantWeights`) · `SRGBTransfer`
(`cms/transfer_functions-inl.h`'s `TF_SRGB::DisplayFromEncoded`) · `FastMath`
(`base/fast_math-inl.h`'s `log2`, `pow2` and `pow`)

Modular and JPEG paths: `ContextTree` (`modular/encoding/enc_encoding.cc`'s
`PredefinedTree`, `enc_modular.cc`'s `ModularFrameEncoder::ComputeTree`) ·
`DCGroupEncoder` (`enc_modular.cc`'s `ModularFrameEncoder::AddVarDCTDC`) ·
`DCPredictor` (`modular/encoding/context_predict.h`'s `ClampedGradient`) ·
`JPEGBlockContextMap` (`enc_frame.cc`'s `ComputeJPEGTranscodingData`,
`ac_context.h`'s `BlockCtxMap::Context`, `enc_context_map.cc`) ·
`JPEGTranscode` (mirrors `enc_frame.cc`'s `ComputeJPEGTranscodingData`
ingestion) · `JPEGOrientation` (`base/exif.h`'s `InterpretExif`,
`jpeg/enc_jpeg_data.cc`'s `SetBlobsFromJpegData`) · `QuantMatrixWriter`
(`enc_quant_weights.cc`'s `DequantMatricesEncode`, `enc_modular.cc`'s
`EncodeQuantTable`)

**Test fixtures.** `Tests/*/Fixtures/` holds intermediate dumps and whole-file
output produced by the reference encoder, used as golden data. No upstream C++
is vendored in this repository.

## What is not

Written against published specifications or original to this project, not
transliterated from libjxl:

- `JPEGParser.swift`, `JPEGHuffman.swift` — baseline JPEG parsing, written to
  ISO/IEC 10918-1 Annex F.
- `JPEGParser.exifOrientation` pre-scan marker walk (`JPEGOrientation.swift`) —
  scans pre-SOS APP1 segments per ISO/IEC 10918-1 before delegating the Exif
  payload to the ported `InterpretExif` above.
- `JPEGRecompression.swift` — `JXLSignature`, the two signatures ISO/IEC
  18181-2 defines, and `Encoder.recompressJPEG`, a convenience entry point
  that composes the ported `JPEGParser` → `JPEGTranscode` → `encodeJPEG` path and
  wraps it in the JPEG container (`JXLContainer.swift`).
- `ReciprocalEstimate.swift` — reproduces Arm's `FPRecipEstimate` as specified in
  the Arm Architecture Reference Manual, to match what libjxl's
  `AdjustQuantBias` gets from Highway's `ApproximateReciprocal` on arm64. Its
  header cites libjxl to explain why the file exists.
- `SectionWriter.swift` — staged section writing, so an entropy code can be
  optimised before anything is emitted. Structurally different from the
  reference's approach.
- `Geometry.swift`, `PlaneBuffer.swift`, `ChromaSubsampling.swift` — tiling and
  buffer handling that the reference expresses inline through Highway;
  reorganised here, though the arithmetic they drive is ported.
- `AdaptiveQuantPipeline.swift` — now holds only the XYB color-space
  conversion. Its per-tile adaptive quantization field (`AdaptiveQuant.swift`,
  `AdaptiveQuantTile.swift`, both deleted) was a port of the
  Highway-vectorized adaptive quantization in `enc_adaptive_quantization.cc`;
  removed because `cjxl -e 4` never runs that computation — the quantizer
  fills a uniform field instead, matching `libjxl`'s own behavior at this
  speed tier rather than carrying a feature the target configuration doesn't
  use.
- `Sources/JXLEncoderApple/` — the platform shim. No upstream counterpart.
- `EntropyDiagnostics.swift` — a coder-loss measurement hook for this
  project's own measurement executable, not part of any encoder's bitstream.
- `EncoderError.swift` — this package's own error type.

## Third-party dependencies

- [swift-numerics](https://github.com/apple/swift-numerics) — Apache License 2.0,
  used for `RealModule` (`pow`, absent from the Swift standard library). It is a
  package dependency, not vendored.

## Trademarks and endorsement

Clause 3 of the licence applies: neither the names of the JPEG XL Project
Authors, Google, nor any contributor may be used to endorse or promote this
package. This is an independent port and is neither produced nor endorsed by
them.
