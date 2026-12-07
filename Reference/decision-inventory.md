# Decision inventory schema

`decision-inventory.tsv` records, for every production encoder decision in this
package, its correspondence to a selected upstream function and configuration,
or its applicable format requirement. Other work cites rows by `id`. Output
comparisons help diagnose correspondence but do not establish it by themselves.

The reference is full libjxl only:

```
libjxl@a7a9c787341cf703dede03c2009fa460cae5e5df   (tag v0.12.0)
```

The target configuration is `cjxl -d <D> -e 4 --container=0` for pixels
(`SpeedTier::kCheetah`, since `-e N` maps to `SpeedTier(10 - N)`) and the same with
`-j 1` for lossless JPEG recompression.

For the JPEG path, the late `--container=0` argument reset does not change the
already-copied `params.jpeg_store_metadata`; original JPEG bytes still reach
the container/reconstruction path. JR-03/04 are met by the container `recompressJPEG` returns, with `jbrd` and
`brob` Exif/XMP boxes, and the codestream header carries the orientation from the first Exif APP1. See [the selected JPEG configuration proof](jpeg-container-configuration.md).

`DecisionInventoryTests` (in `JXLEncoderTests`) enforces every rule below.

## Files

| file | contents |
|---|---|
| `decision-inventory.tsv` | one row per decision, columns below |
| `decision-inventory-exempt.tsv` | Swift source files that hold no production decision, with the reason |

Both are UTF-8, tab-separated, with one header line, LF line endings and no
quoting. Fields never contain a tab, newline or carriage return. Every field is
non-empty, and `-` means "none" where a column allows it.

## Columns of `decision-inventory.tsv`

| # | column | content |
|---|---|---|
| 1 | `id` | Stable id, `^[A-Z]{2,4}-[0-9]{2,3}$`; the prefix names the area (table below). Never renumbered and never reused. A row whose decision disappears from the code is deleted, and its id stays retired. |
| 2 | `swift_file` | Path from the package root, e.g. `Sources/JXLEncoder/ANSCoder.swift`: an existing `.swift` file under `Sources/`. |
| 3 | `swift_symbol` | Type or function that makes the decision, e.g. `ANSHistogramNormalizer.normalize`. `(absent)` when Swift lacks an upstream decision that applies at the target configuration; `swift_file` is then the file where it belongs, the row is `original`, and `upstream_function` names the missing function. A restriction upstream shares at that configuration (e.g. DCT8-only at `-e 4`) is not absent: it gets a row on the Swift symbol that hard-codes it. Never `-`. |
| 4 | `decision` | What is decided, in one line. Never `-`. |
| 5 | `path` | Encode path the decision affects: `pixel`, `jpeg`, `both` or `platform` (the Apple shim). |
| 6 | `upstream` | `libjxl@a7a9c787341cf703dede03c2009fa460cae5e5df`, or `-` when there is no upstream counterpart. libjxl-tiny is never cited here. |
| 7 | `upstream_function` | `lib/jxl/<file>:<Function>` (or `tools/<file>:<Function>` for cjxl flag handling), split at the first colon so the function may be qualified, e.g. `lib/jxl/enc_ans.cc:ComputeBest` or `lib/jxl/enc_ans.h:ANSCoder::PutSymbol`, of the full-libjxl function the decision translates or must be retargeted to. `-` exactly when `upstream` is `-`. |
| 8 | `config` | The upstream configuration that selects that branch, e.g. `-e 4 kCheetah; HistogramParams.ans_histogram_strategy=kApproximate`, or for JPEG `-e 4 -j 1`. `-` exactly when `upstream` is `-`. |
| 9 | `classification` | One of the four classes below. |
| 10 | `verification` | `diffed`, `cited` or `assumed` (below). |
| 11 | `evidence` | Space-separated locations backing the classification (a line may be a range, `:12-20`): the row's own `<swift_file>:<line>` at the audited commit (omitted only for `(absent)`), and, when `upstream` is pinned, at least one `lib/…:<line>` or `tools/…:<line>` at the pin. `inherited-tiny` rows also name the libjxl-tiny source as `tiny:<file>:<function>` (tiny is unpinned). Never `-`. Output comparisons and successful decoding can diagnose behavior but cannot establish source/spec correspondence alone. |
| 12 | `replacement` | Comma-separated (no spaces) Linear issue ids that own this decision, or `-`. An open owner means work remains; a Done owner accepted the decision as policy. Only issues in the checker's `replacementIssues` list are accepted: GER-3388, GER-3389, GER-3392, GER-3404, GER-3409, GER-3617, GER-3640, GER-3703, GER-3766, GER-3835, plus any issue filed for this audit and added to that list. |
| 13 | `notes` | Free text, or `-`. On `adapted` rows, the boundary or specification basis, retained algorithm, and expected output difference; an evidence gap may be added but never substitutes for those items (never `-`). |
| 14 | `fixture` | `-` or a comma list (no spaces) of diagnostic full-libjxl fixture references: `<path>#<category>` for `.sem`, `<path>` otherwise. They record consumed bounded comparisons and never settle source correspondence alone. |

## Classification

| value | meaning |
|---|---|
| `faithful` | Follows the cited upstream algorithm under the cited config, with no identified algorithmic divergence. |
| `adapted` | Uses a justified Swift-boundary adaptation or spec-guided choice while retaining applicable source algorithm decisions. Output may differ; `notes` identify the boundary or specification, retained algorithm, and expected difference. An evidence gap may be stated in addition, never instead. If source behavior conflicts with the specification, record the evidence and resolve which to follow before classifying. |
| `inherited-tiny` | Still follows libjxl-tiny where full libjxl e4 differs; awaiting retargeting (D-3). |
| `original` | Local implementation or policy with no faithful upstream source: a replacement, simplification, omission (`(absent)`) or platform glue. |

## Verification

| value | meaning |
|---|---|
| `diffed` | The Swift was read side by side against the cited upstream function and config. |
| `cited` | The upstream function and config were identified and opened, but not compared line by line. On a row whose `upstream` is `-` there is nothing to identify or compare, so `cited` means only that the Swift was read. |
| `assumed` | Classified from lineage (for example a table libjxl-tiny shares with libjxl) without opening the upstream code. |

## Rules

1. Each file's header line is exactly its column names, in order. Every line has that many non-empty fields and no carriage return.
2. Ids match the pattern, are unique, and use the prefix the table below assigns to the row's `swift_file`. `AC-07` keeps its stable identity at `PixelBlockEntropyModel.swift`; this is the sole relocation exception, and no other `AC` row may move from `ACContext.swift`.
3. `classification`, `verification` and `path` take only the listed values.
4. `upstream` is the pinned revision or `-`; `-` only with `original`. `upstream_function` and `config` are `-` exactly when `upstream` is.
5. Provenance: `swift_symbol`, `decision` and `evidence` are never `-`; `evidence` holds the locations column 11 requires; `upstream_function`, when not `-`, is `(lib|tools)/<path>:<Function>`.
6. `(absent)` rows are `original` with a pinned upstream.
7. `inherited-tiny` rows name a `tiny:` source in `evidence`; `adapted` rows explain the boundary or specification basis, retained algorithm, and expected output difference in `notes`; an evidence gap may be added but never substitutes for that rationale. Source/spec conflicts require an explicit resolution before classification.
8. `replacement` is `-` only when the row is settled: `faithful` or `adapted`, with `diffed` source review or a consumed bounded fixture. Fixture evidence applies only to its named finite witness and does not establish general algorithm correspondence. Every other row names at least one issue from `replacementIssues` as its owner: an open replacement or the issue that accepted the decision. A Done owner's `notes` cite the decision (D-x) or Mark's approval. A kind is named only for an accepted divergence that changes acceptance or output relative to the pin, and is one of: `Scope gap` (libjxl accepts the input; Swift declines it, or reduces it to the supported input (opaque, 8-bit sRGB, one upright frame) before encoding), `API boundary` (a wrapper choice libjxl does not make, which changes acceptance but never output bytes) or `Target pin` (libjxl's own output depends on its build target and one target is chosen). Any other accepted row names no kind and its notes cite the D-x; this includes a row whose accepted output difference an existing D-x already covers (D-71). Its owner is `-`, except that a row this rule leaves unsettled, `original` rows included, keeps the accepting issue. Review checks that citation and whether a tag matches the issue's state; the checker does not.
9. Every `swift_file` (in either file) is an existing `.swift` file under `Sources/`.
10. Coverage: every `.swift` file under `Sources/` has at least one row or an exemption, never both; no file is exempted twice. The exemptions are exactly the agreed set (`DecisionInventory.agreedExemptions`); changing it is a reviewed decision. A file both inventoried and exempt is reported with rules 1–9; a file with neither is reported per source group (`SourceGroup`).
11. `fixtureReference`: every fixture reference is well formed, has pinned full-libjxl provenance, and is compared strictly. A `.sem#category` reference must belong to a semantic comparison descriptor consumed by its test; a path-only stage reference must belong to a stage descriptor consumed by its test. Provenance `consumers` text alone verifies nothing. Fixtures on `inherited-tiny` or `original` rows still must verify but do not settle those rows.

The checker proves shape, not completeness of rows within a file: that one row per decision exists is established by review against the audited code. JPEG context rows may cite dedicated decoded witnesses in `*_context.sem#jpeg_context`; `jpegContextsShareLumaDCBucketAtSampledChromaPositions` and `jpegContextsReadSubsampledLumaDCWhereLumaCodesNoBlock` compare them separately from the ordinary encoder-decision corpus.

## Columns of `decision-inventory-exempt.tsv`

| # | column | content |
|---|---|---|
| 1 | `swift_file` | Path from the package root. |
| 2 | `reason` | Why the file holds no production decision. |

## Id prefixes

| prefix | file |
|---|---|
| `AC` | ACContext.swift |
| `AG` | ACGroupEncoder.swift |
| `AH` | ANSHistogramWriter.swift |
| `AN` | ANSCoder.swift |
| `APE` | ParallelEncoding.swift |
| `AQ` | AdaptiveQuantPipeline.swift |
| `AT` | ACTokenizer.swift |
| `AW` | ANSTokenWriter.swift |
| `BC` | JPEGBlockContextMap.swift |
| `BR` | BrotliEncoder.swift |
| `BW` | BitWriter.swift |
| `CO` | CoeffOrder.swift |
| `CS` | ChromaSubsampling.swift |
| `CT` | ContextTree.swift |
| `DCT` | DCT.swift |
| `DG` | DCGroupEncoder.swift |
| `DP` | DistanceParams.swift |
| `DPA` | DispatchParallelRunner.swift |
| `DPR` | DCPredictor.swift |
| `EC` | EntropyCode.swift |
| `ENC` | Encoder.swift |
| `EW` | EntropyCodeWriter.swift |
| `FA` | FrameAssembly.swift |
| `FM` | FastMath.swift |
| `FC` | Float16Coder.swift |
| `GE` | Geometry.swift |
| `HC` | HistogramCluster.swift |
| `HT` | HuffmanTree.swift |
| `ICC` | ICCProfile.swift |
| `ICCC` | ICCCodec.swift |
| `ICE` | ICCColorEncoding.swift |
| `ICT` | ICCTransform.swift |
| `IH` | ImageHeader.swift |
| `JB` | JPEGReconstruction.swift |
| `JH` | JPEGHuffman.swift |
| `JO` | JPEGOrientation.swift |
| `JP` | JPEGParser.swift |
| `JR` | JPEGRecompression.swift |
| `JC` | JXLContainer.swift |
| `JF` | JPEGCfL.swift |
| `JT` | JPEGTranscode.swift |
| `LZ` | LZ77.swift |
| `PB` | PlaneBuffer.swift |
| `PC` | PrefixCodeWriter.swift |
| `PM` | PixelBlockEntropyModel.swift |
| `PR` | ParallelRunner.swift |
| `PW` | ParallelWork.swift |
| `PX` | PixelBlockEntropyConsumers.swift |
| `QM` | QuantMatrices.swift |
| `QR` | QuantizeRoundtrip.swift |
| `QW` | QuantMatrixWriter.swift |
| `QZ` | Quantizer.swift |
| `RE` | ReciprocalEstimate.swift |
| `SP` | StreamingPlan.swift |
| `SR` | SRGBTransfer.swift |
| `SW` | SectionWriter.swift |
| `TK` | Token.swift |
| `TL` | TreeLearner.swift |
| `XYB` | XYB.swift |
| `APL` | Sources/JXLEncoderApple/JXLEncoderApple.swift |

A new source file gets a new prefix added to this table.
