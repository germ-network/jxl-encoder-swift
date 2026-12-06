# jxl-encoder-swift

[![Apple](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-apple.yml/badge.svg)](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-apple.yml)
[![Linux](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-linux.yml/badge.svg)](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-linux.yml)
[![Android](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-android.yml/badge.svg)](https://github.com/germ-network/jxl-encoder-swift/actions/workflows/ci-android.yml)

A narrow JPEG XL **encoder** in pure Swift, with no `Unsafe*` constructs and no
C or C++ dependencies.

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
| `JXLEncoder` | Portable encoder core. No Foundation or platform frameworks. Linux and Android CI build and test the core and Dispatch adapter. |
| `JXLEncoderDispatch` | Optional synchronous worker scheduler backed by Dispatch. |
| `JXLEncoderApple` | Platform shim. The only target that touches Foundation / CoreGraphics / ImageIO: decodes arbitrary input, handles thumbnails and alpha policy, returns `Data`. |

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
`maxSourceBytes` (640 MB by default). Measured peaks: 110 MB at 2 MP, **503 MB
at 12 MP**, 1388 MB at 48 MP — so a full-size 48 MP photograph needs an
explicitly raised budget.

`maxPixelSize` is the cheaper answer, because ImageIO reaches it by DCT-scaling
*during* the decode rather than after: the same 48 MP source costs 24 MB at
200 px and 176 MB at 2000 px. The budget is applied to that scaled size, so
capping a large photograph is never refused for the source's sake.

To pick a cap from what the device can spare:

```swift
// e.g. from ProcessInfo.physicalMemory, or a per-device-model table
let cap = JXLEncoderApple.maxPixelSize(fitting: budgetForThisDevice)
let jxl = try JXLEncoderApple.encode(
	data: input, maxPixelSize: cap, maxSourceBytes: budgetForThisDevice)
```

`maxPixelSize(fitting:)` returns `nil` when nothing fits — no encode was
measured below ~17 MB, so a caller with only tens of megabytes to spare cannot
use this path at any size, whatever cap it picks. `estimatedEncodeBytes(width:
height:maxPixelSize:)` gives the same estimate directly; it bounds every
measurement taken, over-estimating a large encode by up to about half.

Recompressing a JPEG is far cheaper than re-encoding its pixels — coefficients
cost exactly 6 bytes a pixel at 4:2:0, so that 48 MP photograph needs 279 MB
rather than 1.4 GB. JPEG input takes that path automatically, and it is not
subject to `maxSourceBytes` because it never materialises pixels.

Off Apple platforms, drive the core directly with 8-bit sRGB samples:

```swift
import JXLEncoder

let image = try ImageBuffer(width: w, height: h, samples: rgb, channels: 3)
let bytes = try Encoder.encode(image, distance: 1.0)
```

## Status

Working. Gated against the actual `cjxl -e 4` binary: decode-exactness,
corridor-bounded size, and quality metrics across a real-photo corpus, not
byte-identity — `-e 4` and this port make
different, independently-arrived-at coding choices in places (ANS vs. prefix
selection per section, ordering) that land on the same output size without
matching bit for bit. 200 tests, CI on macOS, Mac Catalyst, iOS Simulator,
Linux, and Android.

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
coefficients are recovered exactly. Progressive, arithmetic-coded, CMYK,
profiled, unsupported-sampling JPEGs and a `maxPixelSize` use the pixel path
instead.

The saving is 1–3%, not the 20% often quoted for JPEG recompression; small
greyscale files come out larger. The reasons to use it are the absence of
generational loss and the memory profile — coefficients cost 6 bytes a pixel at
4:2:0 against roughly 40 for the pixel path, so a 48 MP photograph needs 279 MB
rather than 1.4 GB.

Alpha is flattened onto a background, never preserved.

### Measured

Against the real `cjxl -e 4` binary (v0.12.0, no forced flags — the pinned
gate, not a comparison rigged in either direction), at `distance = 1.0` on
five real photographs:

| photo | this package | `cjxl -e 4` | `cjxl -e 7` |
|---|---|---|---|
| hopper | 10 418 B / 89.72 | 10 307 B / 89.82 | 10 002 B / 90.63 |
| flower | 498 677 B / 87.42 | 496 748 B / 87.68 | 486 257 B / 88.86 |
| macan | 46 033 B / 84.49 | 44 913 B / 85.17 | 41 862 B / 83.50 |
| riaphoto | 27 985 B / 88.62 | 27 234 B / 89.19 | 24 125 B / 90.32 |
| bliznaca | 41 859 B / 87.74 | 40 888 B / 88.21 | 40 711 B / 88.76 |

(bytes / ssimulacra2). This package sits 0.4–2.8% larger than `-e 4` and
within 0.7 ssimulacra2 points of it on every photo — closer to `-e 4` than
`-e 4` is to `-e 7` on macan, where this package's quality actually exceeds
`-e 7`'s. `-e 7` is shown for context, not as the target: it runs full
libjxl's rate-distortion search, adaptive quantization, and variable block
sizes, none of which `-e 4` itself uses.

Smooth synthetic content remains the weak case (see Known limits) — a
1024×1024 gradient comes in at 16 165 B against `-e 4`'s 8 214 B, a gap this
package's DC modular coder, not its quantization or entropy layer, is
responsible for.

JPEG recompression (lossless both sides, `flower.jpg` at matched quality):

| source | this package | `cjxl -e 4 -j 1` |
|---|---|---|
| 4:2:0 | 486 422 B | 456 104 B (+6.7%) |
| 4:4:4 | 609 787 B | 568 375 B (+7.3%) |

On Apple silicon the serial encoder runs at ~10 MP/s and adds ~336 KB to a
stripped iOS binary. The legacy `encodeConcurrently` API remains available for
source compatibility. New callers that need synchronous parallel execution
can use the explicit runner API above. The existing task-group path measured
roughly twice the serial speed:

| size | serial | concurrent |
|---|---|---|
| 600×600 | 0.041 s | 0.017 s |
| 12 MP | 1.34 s | 0.67 s |
| 48 MP | 5.37 s | 2.76 s |

Twice, not fourteen times, on a fourteen-core machine. The AC groups are 92% of
the work, so Amdahl puts the ceiling near 7× — the shortfall is in the group
work itself rather than the serial remainder, most likely allocator contention,
since every group and every stripe within it allocates. Worth revisiting if
encode latency ever matters more than it does now.

### Known limits

- **Use `distance` ≤ 1.0.** Above roughly 1.0 the distance-to-quality mapping
  falls apart: a 600×600 photograph scored 82.3 at d = 1.0 and 64.0 at d = 1.5,
  where libjxl moved 89.3 → 87.3 over the same step. These numbers were
  measured before quantization was retargeted to libjxl.
- **Smooth synthetic content is the weak case.** On gradients libjxl stays near
  ssimulacra2 91–95 across the whole distance range while shrinking far below
  what this encoder reaches.
- Output is deterministic on every architecture, which the reference is not:
  libjxl's `AdjustQuantBias` (`lib/jxl/quantizer-inl.h`) uses Highway's
  `ApproximateReciprocal`, whose result depends on the build target. This
  encoder reproduces the arm64 result (`ReciprocalEstimate`) everywhere.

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

Gates run against the pinned `cjxl`/`djxl` binaries (decode-exactness, size
corridors, quality metrics) and against committed fixtures, each with its origin
recorded in [`Reference/provenance.tsv`](Reference/provenance.tsv).

`djxl` and `ssimulacra2` (from `brew install jpeg-xl`) serve as the independent
decoder and quality metric throughout.

## Scope

**This is a reimplementation, not a new encoder.** It is deliberately narrow: a
Swift transliteration of full libjxl at the pinned `v0.12.0` (`a7a9c787`)
configuration `cjxl -e 4`, following published algorithms and bitstream
decisions, with no novel contributions to the format or to the coding
techniques it uses. Where libjxl disagrees with this port, libjxl is right and
this is a bug.

Gates run against the pinned libjxl; fixture origins are in
[`Reference/provenance.tsv`](Reference/provenance.tsv). Contributions are
welcome within that scope; see [CONTRIBUTING.md](CONTRIBUTING.md).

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
  budget (640 MB by default) is refused. A source that reports no pixel
  dimensions bypasses the check.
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

[NOTICE.md](NOTICE.md) records which files are transliterated from upstream,
which hold generated upstream tables, and which were written against published
specifications instead, along with the dependency licensing.
