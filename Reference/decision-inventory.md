# Decision inventory schema

`decision-inventory.tsv` records, for every production encoder decision in this
package, its correspondence to a selected upstream function and configuration,
or its applicable format requirement. Other work cites rows by `id`. Output
comparisons help diagnose correspondence but do not establish it by themselves.

The reference is full libjxl only, at the revision `LIBJXL_COMMIT` in
[`libjxl.pin`](libjxl.pin). Every upstream location in the inventory is at that
revision.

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
| 1 | `id` | Stable id, `^[A-Z]{2,4}-[0-9]{2,3}$`; the prefix names the file (`DecisionInventory.idPrefixes` in `Tests/JXLEncoderTests/DecisionInventory.swift`; a new source file gets a new prefix there). Never renumbered and never reused. A row whose decision disappears from the code, or moves to another file, is deleted and its id stays retired; a moved decision gets a new row under the new file's prefix. |
| 2 | `swift_file` | Path from the package root, e.g. `Sources/JXLEncoder/ANSCoder.swift`: an existing `.swift` file under `Sources/`. |
| 3 | `swift_symbol` | Type or member that makes the decision, declared in `swift_file`: `Type.member`, optionally with argument labels (`ICCProfile.init(validating:)`). A restriction upstream shares at the target configuration (e.g. DCT8-only at `-e 4`) gets a row on the Swift symbol that hard-codes it. Never `-`. |
| 4 | `decision` | What is decided, in one line. Never `-`. |
| 5 | `path` | Encode path the decision affects: `pixel`, `jpeg`, `both` or `platform` (the Apple shim). |
| 6 | `upstream_function` | `lib/jxl/<file>:<Function>` (or `tools/<file>:<Function>` for cjxl flag handling), split at the first colon so the function may be qualified, e.g. `lib/jxl/enc_ans.cc:ComputeBest` or `lib/jxl/enc_ans.h:ANSCoder::PutSymbol`, of the full-libjxl function the decision translates or must be retargeted to. `-` when there is no upstream counterpart. libjxl-tiny is never cited. |
| 7 | `config` | The upstream configuration that selects that branch, e.g. `-e 4 kCheetah; HistogramParams.ans_histogram_strategy=kApproximate`, or for JPEG `-e 4 -j 1`. `-` exactly when `upstream_function` is. |
| 8 | `classification` | One of the three classes below. |
| 9 | `verification` | `diffed` or `cited` (below). |
| 10 | `evidence` | Space-separated locations backing the classification (a line may be a range, `:12-20`). With an upstream, at least one `lib/…:<line>` or `tools/…:<line>` at the pin; test files may be added as `Tests/…`. Swift code is cited by `swift_symbol`, never by line: another Swift file involved in the decision is named by its bare path. `-` only when `upstream_function` is. Output comparisons and successful decoding can diagnose behavior but cannot establish source/spec correspondence alone. |
| 11 | `replacement` | Comma-separated (no spaces) Linear issue ids that own this decision, or `-`. An open owner means work remains; a Done owner accepted the decision as policy. Only issues in `DecisionInventory.replacementIssues` are accepted; an issue filed for this audit is added there. |
| 12 | `notes` | Free text, or `-`. On `adapted` rows, the boundary or specification basis, retained algorithm, and expected output difference; an evidence gap may be added but never substitutes for those items (never `-`). |

## Classification

| value | meaning |
|---|---|
| `faithful` | Follows the cited upstream algorithm under the cited config, with no identified algorithmic divergence. |
| `adapted` | Uses a justified Swift-boundary adaptation or spec-guided choice while retaining applicable source algorithm decisions. Output may differ; `notes` identify the boundary or specification, retained algorithm, and expected difference. An evidence gap may be stated in addition, never instead. If source behavior conflicts with the specification, record the evidence and resolve which to follow before classifying. |
| `original` | Local implementation or policy with no faithful upstream source: a replacement, simplification, omission or platform glue. |

## Verification

| value | meaning |
|---|---|
| `diffed` | The Swift was read side by side against the cited upstream function and config. |
| `cited` | The upstream function and config were identified and opened, but not compared line by line. On a row without an upstream there is nothing to identify or compare, so `cited` means only that the Swift was read. |

## Rules

1. Each file's header line is exactly its column names, in order. Every line has that many non-empty fields and no carriage return.
2. Ids match the pattern, are unique, and use the prefix `DecisionInventory.idPrefixes` assigns to the row's `swift_file`. The only rows kept at another file are those in `DecisionInventory.relocatedIds`.
3. `classification`, `verification` and `path` take only the listed values.
4. `upstream_function` and `config` are `-` together, and only on `original` rows.
5. Provenance: `swift_symbol` and `decision` are never `-`; `upstream_function`, when not `-`, is `(lib|tools)/<path>:<Function>`, where `<Function>` is a name (starting with a letter or `_`), never a line range; `evidence` holds the locations column 10 requires and cites no Swift line; `notes` cite no `.swift` file by line.
6. `adapted` rows explain the boundary or specification basis, retained algorithm, and expected output difference in `notes`; an evidence gap may be added but never substitutes for that rationale. Source/spec conflicts require an explicit resolution before classification.
7. `replacement` is `-` only when the row is settled: `faithful` or `adapted`, with `diffed` source review. Every other row names at least one issue from `DecisionInventory.replacementIssues` as its owner: an open replacement or the issue that accepted the decision. A Done owner's `notes` cite the decision (D-x) or Mark's approval. Every D-x the inventory cites has an entry in [`decisions.md`](decisions.md). A kind is named only for an accepted divergence that changes acceptance or output relative to the pin, and is one of: `Scope gap` (libjxl accepts the input; Swift declines it, or reduces it to the supported input (opaque, 8-bit sRGB, one upright frame) before encoding), `API boundary` (a wrapper choice libjxl does not make, which changes acceptance but never output bytes) or `Target pin` (libjxl's own output depends on its build target and one target is chosen). Any other accepted row names no kind and its notes cite the D-x; this includes a row whose accepted output difference an existing D-x already covers (D-71). Its owner is `-`, except that a row this rule leaves unsettled, `original` rows included, keeps the accepting issue. Review checks that citation and whether a tag matches the issue's state; the checker checks only that each cited D-x is recorded.
8. Every `swift_file` (in either file) and every `Sources/` path in `evidence` is an existing `.swift` file under `Sources/`, and `swift_symbol` is declared in `swift_file`. Every `Tests/` path in `evidence` is an existing file; a cited line range lies inside it and holds a line that starts a `@Test`/`@Suite`, a function, initializer or type, or a `static let`/`static var`. The checks are lexical: for the symbol, the last name follows a declaration keyword, or continues a `case`/`var`/`let` comma list (an `init` needs `init(`), and the other names and labels appear somewhere in the file.
9. Coverage: every `.swift` file under `Sources/` has at least one row or an exemption, never both; no file is exempted twice. `decision-inventory-exempt.tsv` is the exemption list; changing it is a reviewed decision. A file both inventoried and exempt is reported with rules 1–8; a file with neither is reported per source group (`SourceGroup`).

The checker proves shape, not completeness of rows within a file: that one row per decision exists is established by review against the audited code. A fixture covers only its named finite witness; the fixture→test link is `consumers` in [`provenance.tsv`](provenance.tsv), and a row reaches its witnesses through the test files in its `evidence`.

## Columns of `decision-inventory-exempt.tsv`

| # | column | content |
|---|---|---|
| 1 | `swift_file` | Path from the package root. |
| 2 | `reason` | Why the file holds no production decision. |
