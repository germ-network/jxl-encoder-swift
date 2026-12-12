# Accepted decisions

Inventory rows (`decision-inventory.tsv`), tests and comments cite these by id
(`D-x`). Each entry states what was decided and why. Ids are not contiguous:
only the decisions the repository cites are recorded here. An entry is never
reworded to change its meaning; a later decision supersedes it and says so.
`DecisionInventoryTests` checks that every id the inventory cites has an entry.

Line numbers are in libjxl at the revision in [`libjxl.pin`](libjxl.pin).

## D-2: JPEG quantization tables follow T.81 active-table semantics

When a JPEG redefines a DQT table, each component uses the table active at its
scan, as ITU-T T.81 specifies, rather than libjxl's binding to the first
definition. Where the two differ, the standard governs; the divergence is
documented and tested. A DQT that arrives after the first SOS is covered by
the same decision (D-62 R-5).

## D-3: Every positive finite distance is accepted

The encoder takes any positive, finite distance: no rejection above 25, the
0.05 normalization, `pow` in source order, a quantized DC of at least 1, and
the automatic 2x resampling roles libjxl gives the original and effective
distance. There is no lossless mode, so distance 0 is not offered. The
public distance API (DP-10) is approved as is.

## D-4: An unrepresentable chroma-from-luma winner uses zero correlation

When the correlation search's winner is +128, which an `Int8` factor cannot
hold, both prediction and serialization use 0. C++ narrowing would wrap the
value instead. Using one value in both places keeps the stream consistent;
the divergence is explicit and tested.

## D-9: The ICC rendering intent is read big-endian

The ICC specification stores the rendering intent big-endian. The encoder
reads it that way, while libjxl takes the smaller of the big- and
little-endian readings (`jxl_cms.cc:1007-1032`), so a byte-reversed intent libjxl accepts declines
here to the pixel path.

## D-13: Brotli is an RFC 7932 encoder, not a libbrotli port

The Brotli stream for JPEG reconstruction data (`jbrd`) and metadata boxes
(`brob`) comes from a pure-Swift encoder written against RFC 7932, checked by
independent decoders (reference `brotli` and a peer), exact round trips and
mutation-sensitive invariants. It does not retain libbrotli's compression
algorithm, so byte parity with libjxl is not a goal and compression ratio can
differ. This is a deliberate exception to source-faithful translation for
this component; the encoded data round-trips exactly.

## D-18: BR-01 is `original`, owned by the reconstruction issue

`BrotliEncoder.compress` is classified `original`/`diffed` against the call
site `enc_jpeg_data.cc:321-341`, and its owner is the issue that accepted the
divergence. It follows the precedent that the owner column names the issue
that accepted a deviation (see D-43).

## D-20: libjxl's jbrd Brotli quality is 9 under cjxl

libjxl sets the jbrd quality from `cparams.brotli_effort`, falling back to
`11 - speed_tier` (5 at `-e 4`) only when it is negative
(`enc_jpeg_data.cc:323-324`). cjxl always sets `brotli_effort = 9`
(`cjxl_main.cc:563`, `:752`), so the inventory configuration `cjxl -e 4 -j 1`
uses quality 9; library callers that leave it unset get 5. Notes describe the
encoder as retaining no libbrotli algorithm at either quality. D-13 is
unchanged.

## D-39: Profiles libjxl detects as PQ or HLG take the pixel path

A colour profile that libjxl detects as PQ or HLG is detected the same way
and declined for recompression, so the input falls back to the pixel path.
HDR output stays out of scope. An A2B-only profile whose cicp libjxl's
`ApplyCICP` applies as PQ or HLG stays declined; a cicp `ApplyCICP` declines
is admitted as linear (D-62 R-8).

## D-43: The owner column names the issue that owns a decision

A row's `replacement` names its owner. An open issue means work remains; a
Done issue accepted the decision as permanent policy, and the row's notes
cite the D-x. This is rule 7 of `decision-inventory.md`.

## D-45: The public linear transfer function option is removed

The public `transferFunction:` option, which labelled sRGB-derived XYB as
linear, is removed with a changeset. `TransferFunction` stays internal for
the libjxl linear crosscheck and header tests, so IH-05 keeps a row as
`original`.

## D-46: Alpha and colour-managed pixel input are out of scope

Pixel input is opaque 8-bit sRGB. Alpha and colour-managed input (APL-01,
APL-02, PB-03, IH-12, SR-02, ENC-01) are declared out of scope, and their
rows are accepted policy under D-43.

## D-47: Platform and API policy rows are accepted

APL-04, APL-05, APL-06, APL-07, APL-11, ENC-09, JR-01 and JR-02 record
choices of the Apple and Swift API surface that libjxl does not make. They are
accepted as permanent policy under D-43.

## D-53: Orientation is written into the image header

As libjxl does (`image_metadata.cc:296-302`, `:344-346`), the encoder writes
the orientation into the codestream header, taken from the first Exif APP1
with `InterpretExif` translated exactly (`enc_jpeg_data.cc:374-392`,
`exif.h:27-86`). The Apple-side orientation gate is removed.

## D-54: Every writer uses one level-10 container wrapper

When a file needs level 10 (past 2^18 a side, 2^28 pixels, or an ICC profile
over 2^22 bytes), every writer, `encodeJPEG` included, emits the same
container: signature, `ftyp`, `jxll(10)`, `jxlc`, sized as libjxl sizes large
boxes (`encode.cc:956-966`). `encodeJPEG` is otherwise the codestream-only
API; `recompressJPEG` writes the reconstruction and metadata boxes.

## D-55: Progressive JPEG input takes the pixel path

Progressive (SOF2) input is out of scope for lossless recompression; it is
declined and encoded from decoded pixels (JR-01). JP-09 is re-reviewed if
this changes.

## D-56: Resource-limit and API policy rows are accepted

APL-08, JP-05 and JP-09 are permanent API and resource policy under D-43:
acceptance changes only past a caller-settable budget or for inputs libjxl
also rejects, and output bytes never change. ENC-16 and JP-11 are `adapted`,
citing D-39 and D-47.

## D-57: The reciprocal estimate reproduces arm64 FRECPE everywhere

libjxl's reciprocal estimate depends on the Highway target it is built for.
The encoder reproduces the arm64 FRECPE estimate (with flush-to-zero) on
every platform; it is bit-exact against `vrecpeq_f32` for all reachable
inputs. Other Highway lane-count and reduction-order choices that depend on
the target follow the same pin and are labelled `Target pin`.

## D-59: ENC-19 is `adapted`

ENC-19's note describes the JPEG metadata box difference between
`encodeJPEG` and `recompressJPEG`, the same reasoning as the level-10 rows,
so the row is `adapted`/`diffed` with no code change.

## D-60: Scope gap covers inputs reduced to the supported input

`Scope gap` covers both inputs libjxl accepts that Swift declines and inputs
Swift reduces to the supported input (opaque, 8-bit sRGB, one upright frame)
before encoding. This wording is in rule 7.

## D-62: Verification rulings

The rulings the inventory cites by number:

- **R-2.** The reference is the pinned arm64 clang build, including its
  default floating-point contraction. Scalar expressions libjxl's build
  contracts into fused multiply-adds are mirrored with `addingProduct`. This
  extends D-57.
- **R-5.** A DQT after SOS is covered by D-2.
- **R-8.** ICC handling follows libjxl, with a test; refined in D-39.
- **R-9.** GIF input, which cjxl encodes losslessly, is a `Scope gap`, and the
  default distance is pinned by a test.
- **R-10.** APL-05 is split: the decoded-size budget is an `API boundary`;
  the downscale to a caller's cap is a `Scope gap` (APL-12).

## D-70: Contracted expressions in LZ77 and the tree learner are fused

Under D-62 R-2, the contracted floating-point sites in `LZ77.swift` and
`TreeLearner.swift` are fused to match the pinned build, with a witness test
where the difference is observable and a source search as evidence where it
is not. The ICC-path sites are separate follow-up work.

## D-71: Rule 7 kinds

Recorded as rule 7 of [`decision-inventory.md`](decision-inventory.md): a
kind (`Scope gap`, `API boundary`, `Target pin`) is named only for an
accepted divergence that changes acceptance or output; a row whose accepted
output difference an existing D-x covers cites that D-x and names no kind.

## D-80: The block-context cluster sort keeps Swift's tie order

`FindBestBlockEntropyModel` merges its lowest-count clusters after a
`std::sort` by count (`enc_heuristics.cc:169-171`), and the C++ standard
leaves the order of equal counts unspecified, so libjxl's context map depends
on its standard library. AC-07 sorts with Swift's `Array.sort` and does not
reproduce libc++'s order: when counts tie, the map can differ (the tie
witness records 51 differing entries). The codestream stays valid, since the
standard leaves this encoder choice open, and reproducing one library's
unstable-sort internals would add an algorithm libjxl itself does not
specify. The difference is accepted. No rule 7 kind applies (the order
matches no libjxl build, so it is not a `Target pin`), and the row, being
`adapted`/`diffed`, has owner `-`.
