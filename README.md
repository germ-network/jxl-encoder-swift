# jxl-encoder-swift

[![Apple](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-apple.yml/badge.svg)](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-apple.yml)
[![Linux](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-linux.yml/badge.svg)](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-linux.yml)
[![Android](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-android.yml/badge.svg)](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-android.yml)

A narrow JPEG XL **encoder** in pure Swift, with no C or C++ dependencies. The
encoder core uses no `Unsafe*` pointer APIs; the Apple shim reads one
CoreGraphics bitmap through `bindMemory`.

Apple platforms decode JPEG XL natively (iOS 17+, macOS 14+) but ship no
encoder — `public.jpeg-xl` is absent from `CGImageDestinationCopyTypeIdentifiers()`
as of macOS 27 and iOS 26. This package fills that gap.

The encoder began as a port of Google's simplified reference encoder
[libjxl-tiny](https://github.com/libjxl/libjxl-tiny) and is now retargeted to
match one exact named configuration of full
[libjxl](https://github.com/libjxl/libjxl): `cjxl -e 4` — lossy VarDCT, XYB
color, 8×8 blocks. It targets photographic content at display and thumbnail
sizes.

## Targets

| Target | Contents |
|---|---|
| `JXLEncoder` | Portable encoder core. No Foundation or platform frameworks: it imports only swift-numerics' `RealModule` (for `pow`, `exp` and `log2`) and the toolchain's `Synchronization`. Linux and Android CI build and test the core and Dispatch adapter. |
| `JXLEncoderDispatch` | Optional synchronous worker scheduler backed by Dispatch (imports Foundation). |
| `JXLEncoderApple` | Platform shim. The only target that touches CoreGraphics / ImageIO: decodes arbitrary input, handles thumbnails and alpha policy, returns `Data`. |

Linux CI fails if the core imports Foundation. The `jxlencode` and `jxlbench`
executables also import it.

## Usage

```swift
import JXLEncoderApple

// Any ImageIO-decodable input. Eligible full-size JPEGs recompress losslessly
// and declare EXIF orientation in the header; everything else (thumbnails
// included) bakes it into pixels. `maxPixelSize` caps the longest edge.
let jxl = try JXLEncoderApple.encode(data: jpegData, distance: 1.0)
let thumb = try JXLEncoderApple.encode(
	data: jpegData, distance: 1.0, maxPixelSize: 200)
```

For synchronous pixel encoding with an explicit worker bound, add the
`JXLEncoderDispatch` product and use its runner:

```swift
import JXLEncoder
import JXLEncoderDispatch
import JXLEncoderApple

let runner = try DispatchParallelRunner(maximumWorkers: 4)
let bytes = try Encoder.encode(imageBuffer, distance: 1.0, runner: runner)
let appleData = try JXLEncoderApple.encode(data: pngData, runner: runner)
```

Runner-based APIs require iOS 18 or macOS 15 and block the calling thread until
encoding completes. `maximumWorkers` bounds active pixel work in each run;
concurrent encodes have separate limits. Existing serial and async APIs remain
available. Eligible full-size JPEGs keep using the serial coefficient
recompression path and do not invoke the runner.

`distance` is a positive finite butteraugli target: lower is higher quality.
Zero is unsupported, values below 0.05 are normalized to 0.05, and values at
10 or above select automatic 2x resampling. See the [distance surface](Reference/distance-surface.md)
for accepted values and the original/effective distance roles. Input carrying
alpha is composited onto `alphaPolicy`'s background, white by default.

### Memory

Encoding is memory-hungry and untrusted headers are cheap to write, so
`encode(data:)` estimates what a source will cost and refuses to start past
`maxSourceBytes` (640 MiB by default). That admits about 14 MP: a 12 MP encode
peaked at **503 MiB**, and a full-size 48 MP photograph at 1388 MiB, so it
needs an explicitly raised budget. These peaks, and the 24 MiB below, are
constants recorded in `BudgetEstimateTests`, not re-measured by the tests.

`maxPixelSize` is the cheaper answer, because ImageIO reaches it by DCT-scaling
*during* the decode rather than after: the same 48 MP source costs 24 MiB at
200 px. The budget is applied to that scaled size, so capping a large
photograph is never refused for the source's sake.

To pick a cap from what the device can spare:

```swift
// e.g. from ProcessInfo.physicalMemory, or a per-device-model table
let cap = JXLEncoderApple.maxPixelSize(fitting: budgetForThisDevice)
let jxl = try JXLEncoderApple.encode(
	data: input, maxPixelSize: cap, maxSourceBytes: budgetForThisDevice)
```

`maxPixelSize(fitting:)` returns `nil` when nothing fits: the estimate carries
a fixed 80 MiB working set at any size, so a caller with only tens of megabytes
to spare cannot use this path, whatever cap it picks. `estimatedEncodeBytes(width:
height:maxPixelSize:)` gives the same estimate directly; it bounds every
measurement taken, over-estimating a large encode by up to about half.

Recompressing a JPEG is far cheaper than re-encoding its pixels — coefficients
cost exactly 6 bytes a pixel at 4:2:0, so that 48 MP photograph needs 279 MiB.
JPEG input takes that path automatically. It is not subject to `maxSourceBytes`
because it never materialises pixels; `maxCoefficientBytes` (512 MiB by
default) bounds it instead.

Off Apple platforms, drive the core directly with 8-bit sRGB samples:

```swift
import JXLEncoder

let image = try ImageBuffer(width: w, height: h, samples: rgb, channels: 3)
let bytes = try Encoder.encode(image, distance: 1.0)
```

## Status

Working. A locally run gate requires pixel encodes and JPEG recompression to
be byte-identical to the pinned libjxl encoder at effort 4 over a corpus of
images and distances (see [Development](#development)). CI runs on macOS, Mac Catalyst,
iOS Simulator, Linux and Android.

Implemented: lossy VarDCT (8×8), XYB color, uniform quantization matching
`-e 4`'s own (non-adaptive) field, ANS and prefix entropy coding chosen per
section, DC modular sub-encoder, chroma subsampling, alpha flattening, and
baseline JPEG recompression. A bare `FF 0A` codestream decodes through ImageIO
on macOS and iOS — no ISOBMFF container needed. Images beyond level 5's limits (a side over 2^18, more than 2^28 pixels, or an ICC profile over 4 MiB) come back in libjxl's level 10 container instead (signature, `ftyp`, `jxll`, one `jxlc` box). `recompressJPEG` is the exception: it returns libjxl's JPEG container, from which djxl rebuilds the source JPEG byte for byte.

**JPEG input is recompressed rather than re-encoded.** For supported baseline
JPEGs, the source quantized coefficients and tables are carried into the JPEG XL
stream without an inverse transform or requantization. Unprofiled RGB and
YCbCr sources use separate frame signaling; RGB requires 1×1 sampling. Its DC
coding includes the JPEG decoder's integer offset `1024 / q00`. When `q00` does
not divide 1024, that integer offset can leave a fractional source-unit
difference after decoding and rounding, even though the original JPEG
coefficients are recovered exactly. An embedded ICC profile that libjxl
accepts is carried into the header. Other JPEGs use the pixel path instead,
among them progressive, lossless, differential, arithmetic-coded, CMYK and
non-8-bit JPEGs, RGB JPEGs not sampled 1×1, JPEGs with an ICC profile libjxl
would not accept or reconstruction data libjxl's container cannot express,
JPEGs over the coefficient budget, and any JPEG that a `maxPixelSize` actually
shrinks.

The reasons to use recompression are the absence of generational loss and the
memory profile (see [Memory](#memory)).

Alpha is flattened onto a background, never preserved.

### Determinism

libjxl's output depends on how it was built. `AdjustQuantBias`
(`lib/jxl/quantizer-inl.h`) uses Highway's `ApproximateReciprocal`, whose result
depends on the SIMD target, and clang contracts some scalar `a ± b·c`
expressions into a single fused multiply-add. This encoder follows the pinned arm64 clang build
on every target: `ReciprocalEstimate` reproduces the arm64 reciprocal estimate,
and where that build fuses an expression on the effort 4 pixel path, this
encoder uses a fused multiply-add too. The ICC-profile arithmetic is not yet
fused this way. This does not make the whole encoder's output byte-identical
across hosts: other floating-point paths, including `libm` calls such as `pow`
and `log2`, are not made target-independent.

## Development

The reference implementation is pinned to full `libjxl` at `v0.12.0` (`a7a9c787`),
with its build recipes, pin checks, and configuration described in
[`Reference/BUILD-libjxl.md`](Reference/BUILD-libjxl.md). To fetch and build the
pinned binaries:

```bash
Reference/fetch-libjxl.sh
Reference/build.sh
```

This builds the reference encoder `cjxl` (Release, evaluated at `-e 4`), `djxl` (Release), and debug decoder `djxl-dbg` into `Reference/build/`.
The parity gate below needs `jxl-harness` instead, built into
`Reference/build/harness/` by `Reference/build-harness.sh`.

The main gate is `CorpusParityTests`: Swift's output must be byte-identical to
`jxl-harness encode` (libjxl's API at effort 4) for every corpus image and
distance, and for the corpus JPEG recompressions.
[`Reference/corpus-parity-divergences.tsv`](Reference/corpus-parity-divergences.tsv)
lists the cases expected to differ; it lists none today. Fixture origins are
recorded in [`Reference/provenance.tsv`](Reference/provenance.tsv), and for the
ICC profiles under `Reference/fixtures/` in its
[README](Reference/fixtures/README.md). `Reference/regenerate-fixtures.sh`
reruns every fixture generator and fails if a committed fixture or provenance
row changes.

Tests that need a reference tool read its path from an environment variable and
are reported as skipped, not passed, when it is unset. CI sets only
`DJXL_REFERENCE` (Ubuntu's djxl, libjxl 0.7.0) and `BROTLI_REFERENCE`, on Linux;
the corpus parity gate and the other harness-gated suites run locally. See
[Local gate run](Reference/BUILD-libjxl.md#local-gate-run) for the variables and
commands.

## Scope

**This is a reimplementation, not a new encoder.** It is deliberately narrow: a
Swift transliteration of full libjxl at the pinned `v0.12.0` (`a7a9c787`)
configuration `cjxl -e 4`, following published algorithms and bitstream
decisions, with no novel contributions to the format or to the coding
techniques it uses. Where libjxl disagrees with this port, libjxl is right and
this is a bug.

Contributions are welcome within that scope; [CONTRIBUTING.md](CONTRIBUTING.md#what-fits)
says which fit.

### Out of scope

- **Alpha.** `JXLEncoderApple` composites transparency over a background
  colour (white by default); `AlphaPolicy.preserve` throws. A fourth channel
  passed to the core directly is ignored, not composited. No alpha channel is
  encoded or signalled.
- **Colour-managed pixel input.** The core treats samples as 8-bit sRGB with no
  colour management; `JXLEncoderApple` draws every source into 8-bit sRGB
  first, so wide-gamut and high-bit-depth input is reduced to it.
- **Animation and multi-image sources.** Only the first image of a source is
  encoded; further frames are dropped.
- **EXIF orientation on pixel encodes.** Full-size JPEG recompression records
  the source's Exif orientation in the codestream header; pixel-path encodes
  (including thumbnails and `ImageBuffer` input) bake orientation into the
  pixels instead.
- **Resource control beyond a budget.** `maxPixelSize` caps the longest
  edge during decode, and a source whose estimated encode memory exceeds the
  budget (640 MiB by default) is refused. A source that reports no pixel
  dimensions bypasses the check.
- **Progressive JPEG recompression.** Progressive JPEGs take the pixel path.
- **JPEGs past the coefficient budget.** `recompressJPEG` declines a JPEG whose
  coefficient planes would exceed `maxCoefficientBytes` (512 MiB by default),
  or whose entropy-coded data is shorter than two bits per coded block, before
  allocating them. `JXLEncoderApple` then takes the pixel path.
- **An effort setting.** There is one fixed behaviour targeting `cjxl -e 4`;
  `distance` is the only quality control.
- **Reporting why a JPEG could not be recompressed.** When a JPEG cannot be
  recompressed losslessly (for example a parse failure or an unsupported ICC
  profile), `recompressJPEG` returns `nil` and the caller falls back to
  encoding decoded pixels.
- **Re-encoding JPEG XL input.** `JXLSignature.matches` recognises input that
  is already JPEG XL so the caller can keep it as it is; `encode(data:)` does
  not check for it.

## License

BSD-3-Clause, the same licence as the reference implementation — see
[LICENSE](LICENSE), which carries this project's copyright and the JPEG XL
Project Authors', since the port is a derivative work of libjxl v0.12.0.

[NOTICE.md](NOTICE.md) carries the third-party attributions, including
skcms's.
