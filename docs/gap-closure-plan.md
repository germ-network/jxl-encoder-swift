# Retargeting the port to full libjxl at a named configuration (issue #2)

Plan of record. The port's reference changes from libjxl-tiny to **full
libjxl, implemented incrementally as a ladder of exact, reproducible command
lines** — `cjxl -e 4`, then `-e 5`, and so on. Everything this encoder emits
should converge to what the current rung's command emits; every stage where
we differ, the named command is right and this is a bug. No feature is
chosen by our own cost/benefit ranking, and no rung is chosen by comparison
to what this project shipped before — each rung is exactly what that `-e N`
invocation does, nothing added, nothing forced on. The implementation
surface grows rung by rung toward full libjxl; there is no fixed stopping
point.

## Why a named configuration

libjxl-tiny is itself a hybrid of full libjxl's speed tiers: 8×8-only
blocks (matching effort ≤4), a real adaptive-quant field (a ≥e5 feature —
e4 uses a uniform field), and prefix codes (which cjxl's VarDCT path never
emits at any effort). No `cjxl` invocation reproduces it. Continuing to
extend tiny feature-by-feature, ranked by measured payoff, would compound
that into a third codebase matching neither upstream — with no reference
left to instrument when output diverges. A named configuration keeps the
discipline that found every real bug in this project: when in doubt, run
the reference command, instrument it, and diff.

## The named target — rung 1

```
cjxl <input> <output>.jxl -d <distance> -e 4 --container=0
```

pinned at cjxl v0.12.x, plus `-j 1` for JPEG input (the recompression
path). **No forced flags.** Every setting `cjxl -e 4` picks by default is
what this rung implements, including gaborish and EPF defaulting off —
confirmed at the source: `SpeedTier::kCheetah` (= e4) is the tier
`AcStrategyHeuristics::ProcessRect` uses for DCT8-only fill, and gaborish
only turns on by default starting at `kHare` (e5), per `common.h`'s tier
comments. e4 is not chosen because of how it compares to anything this
project shipped before — that comparison caused real diversions during
Phase A (a filter-flag decision driven by "does this beat e7", not by what
e4 actually does) and is dropped as a criterion. e4 is chosen because it is
the simplest rung to reach first:

For JPEG input, `--container=0` does not disable the reconstruction or
metadata behavior reached through the retained original JPEG bytes in the
pinned cjxl configuration. The historical JPEG size observations below use a
reconstruction-enabled reference and are not evidence for a bare codestream.
JR-03/04 therefore remain programme work; ICC and orientation decoded meaning
remain required, with no blanket metadata waiver or programme feature
exclusion. See [the selected JPEG configuration proof](../Reference/jpeg-container-configuration.md).

- **e1–e4 are DCT8-only.** `AcStrategyHeuristics::ProcessRect` fills the
  whole strategy image with DCT8 at `speed_tier >= kCheetah` (= e4). The
  existing 8×8-only core is a *correct implementation choice* for this
  rung, not a divergence.
- **The transcode effort ladder plateaus by e3**, so e4 loses nothing
  there (456,104 bytes at e3 vs 456,100 at e7 on the reference JPEG;
  verified at Phase A — e4 lands exactly on the plateau).
- **e4 excludes the expensive tail** — patches/dots/splines (e7 defaults),
  error diffusion (e6), AC-strategy search and the adaptive quant field
  (e5), gaborish/EPF (e5 defaults), and the butteraugli iteration loops
  (e8+) — by configuration, not by our judgment. Every one of those is a
  later rung; see "Growing past e4" below.

For reference only, not as a gate — measured on the corpus (2026-08-08,
d=1.0, ssimulacra2 / bytes), plain e4 against what jxl-coder shipped:

| image | e4 (this rung) | e7 (old jxl-coder default) | ours today |
|---|---|---|---|
| hopper | 89.82 / 10,307 | 90.63 / 10,002 | 82.70 / 8,413 |
| macan | 85.17 / 44,913 | 83.50 / 41,862 | 76.94 / 33,303 |
| bliznaca | 88.21 / 40,888 | 88.76 / 40,711 | 83.32 / 37,644 |

## What the measurements overturned (2026-08-08)

Recorded because the plan's shape depends on them:

- **Variable block sizes are not the smooth-content gap.** The 1024×1024
  gradient: ours 17,165 bytes; cjxl e4 — DCT8-only, same as us — 8,214;
  e7 with full block search 7,809. The 2.1× gap on smooth content is the
  entropy layer, not transforms. (An earlier inference in issue #2 blamed
  block sizes; it is wrong, and block sizes are now out of scope entirely.)
- **The transcode gap is pure entropy layer.** cjxl `-j 1` effort ladder:
  e1 = 482,165, e3 = 456,104, e7 = 456,100 vs ours 539,619 on a 546,797
  source. CfL ablation moved 0–0.5%. Even minimum-effort ANS beats our
  optimized prefix codes by 10.6%; our shipped transcode saves only 1.3%
  against the source JPEG.
- **Our quality deficit is substantially rate calibration.** At the same
  nominal distance we emit 9–35% fewer bytes than e4 and score 5–8 points
  lower — tiny operates at a lower point on the rate-distortion curve at
  equal `d`. e4 achieves its quality with a *uniform* quant field
  (`q = 0.79/d`), which tiny's adaptive-quant field replaces — so aligning
  with e4 likely means *deleting* AdaptiveQuant, not improving it.
  Confirmed by a matched-size check in Phase A before deletion.

## Phase A — pin the target and bound the work (no porting)

- A1. Filter-flag sweep: e4 × {gaborish on/off} × {epf 0–3} on the corpus,
  ssimulacra2 + bytes. Output: confirm what e4's real defaults are and
  what they cost, so rung 1 implements them exactly rather than by guess.
- A2. Matched-size RD check: our encoder at reduced `d` until size matches
  e4's per image; compare ssimulacra2. Confirms (or refutes) the
  rate-calibration reading and the AdaptiveQuant deletion.
- A3. Shannon-bound instrumentation on our clustered histograms: splits
  entropy gap into coder loss (prefix vs bound) and context-model loss
  (bound vs e4 actual); sets Phase B's size-corridor threshold.
- A4. Transcode e4 plateau verification; corpus regeneration script
  committed under `Reference/` (the measurement corpus lives in ephemeral
  scratch today and has already been wiped once).

## Phase A results (2026-08-08)

All four steps ran.

**A1 — confirms e4's real defaults are gaborish off, EPF irrelevant.**
Across the full gaborish × epf 0–3 grid on six corpus images: the epf
setting moved size by ≤4 bytes and ssimulacra2 by ≤0.3 regardless of
gaborish — noise, and consistent with EPF's sigma field being driven by
the quant field, which is uniform at e4. Gaborish is the whole filter
effect: +1.0 to +3.1 points for +7–31% size when forced on. Neither is
part of rung 1 — `cjxl -e 4` unmodified doesn't enable them, so this port
doesn't either. (The comparison to e7's quality that earlier drove a
should-we-force-gaborish debate is recorded above as reference data only;
it is not why gaborish is off here — it's off because e4 is off.)

**A2 — calibration is real but insufficient.** Encoding our RD curve
(d 1.0 → 0.4) and reading it at e4's size per image: still 1.8–3.5 points
below e4 at matched bytes on every photo. The gradient is categorical —
our size floor is ~16–17 KB at any distance vs e4's 8.2 KB. The deficit at
matched size is the entropy layer showing up on the quality axis: bits
spent on coding overhead are bits not spent on signal. Consequence: the
AdaptiveQuant deletion cannot be judged until after Phase B — the
quant-field comparison is confounded until the entropy layer is fixed.
Decision deferred to a post-B re-measure, not abandoned.

**A3 — the gap is modeling more than coding.** Instrumented split
(`jxlencode --entropy-report`), on the 4:2:0 transcode's 83.5 KB gap:

| component | share |
|---|---|
| prefix coder vs Shannon bound, current clustering | ~11 KB (2–3%) |
| clustering ceiling — tiny stages tokens through its static tables' 8 buckets; clustering the full context space at libjxl's limit of 128 yields 53 AC clusters | ~42 KB (10.9%) |
| residual: libjxl's richer context definitions, coefficient reordering, DC modular modeling, signaling | ~30 KB |

"Port the ANS serializer behind the existing seam" is therefore *not
sufficient*: Phase B must also cluster the full context space (replacing
the staged-bucket re-clustering inherited from tiny) and port libjxl's
context assignment for the transcode. Pixel-path DC on smooth content is
the one place the coder itself dominates (29% coder loss on the gradient's
modular DC — prefix's whole-bit floor on skewed distributions).

Instrumentation landed as emission-neutral changes, verified by the
byte-exact suite: staging now retains original token contexts (maps
compose identically at write-out), and `EntropyDiagnostics` +
`jxlencode --entropy-report` produce the split on demand.

**A4 — transcode e4 = e3 = the plateau** (456,104 / 568,375 bytes),
so `-e 4` serves both paths. Corpus regeneration is committed as
`Reference/make_corpus.sh`.

## Phase B — entropy back-end (both paths benefit)

Port from full libjxl, in dependency order (scope updated by A3 — the
serializer alone recovers only ~11 KB of the 83.5 KB transcode gap):

- [x] Full-context-space clustering at libjxl's limit of 128, replacing
  the staged-bucket re-clustering inherited from tiny's static tables —
  the single largest measured component. **Landed 2026-08-08** — see
  "Progress" below; recovered ~41–56 KB of the 83.5 KB transcode gap
  measured at Phase A.
- [x] libjxl's adaptive context assignment for transcoded JPEG (block
  context map). **Landed 2026-08-08** — see "Landed" below. Recovers only
  ~1.1–2.3 KB, far less than originally estimated; most of the remaining
  gap is elsewhere in the bundle this item's estimate came from.
- [ ] ANS serializer: `enc_ans.cc` table build, alias table, reverse-order
  stream writer. **Built 2026-08-08, not yet activated — see "ANS: built,
  gated off pending a bug" below.**
- Histogram clustering drift-check: our `HistogramCluster` (from tiny)
  against `enc_cluster.cc` (372 lines) at e4 settings.
- Coefficient reordering, which e4 enables: `enc_coeff_order.cc` (334) +
  `coeff_order.cc` (158) — now the most likely holder of the remaining
  transcode gap; re-attribute against real measurement once it lands,
  not against the pre-correction estimate.

The existing tokenization/context-map/hybrid-uint machinery is shared by
both back-ends in libjxl's own architecture (`use_prefix_code` per
section), so this is a new serializer behind an existing seam. The prefix
serializer is deleted when the corridor gate passes — the named target
never emits it, and keeping it would be preserving tiny through the back
door.

Gates: djxl decodes everything; JPEG transcode stays coefficient-exact vs
the source's dumped coefficients (existing gate); ImageIO decodes
everything (existing CI); transcode size within the A3-derived corridor of
the named command (expected ≤3%); pixel-path decoded pixels unchanged
(serialization cannot alter them — assert it).

### Progress: full-context clustering landed (2026-08-08)

Shipped ahead of the ANS serializer, since it needed none of the C++ port:
`SectionOptimizer.optimize` clustered from histograms pre-bucketed through
the base code's static context map (≤8 buckets) before ever running
`HistogramCluster.cluster`. That pre-bucketing is a faithful port of
tiny's actual behavior — confirmed at the source
(`libjxl-tiny/encoder/enc_frame.cc`'s `OptimizeSections` builds histograms
sized to `code->num_prefix_codes`, and `ClusterHistograms`' `kClustersLimit
= 8` is hardcoded — not a simplification our port introduced, tiny's real
optimizer has the same ceiling). It is not full libjxl's behavior:
`enc_context_map.h`'s `kClustersLimit = 128`, and full libjxl clusters the
raw token contexts directly.

Changed `optimize` to build histograms over the full raw context space
(`baseCode.contextCount` — 1980 for AC, 45 for DC) and cluster at limit
128; `contextMap` then spans the full space directly, so the prior
base-code composition step is gone. Emission-neutral for every existing
fixture (all 191 tests across both suites still pass unchanged) because
none reaches a scale where more than 8 natural clusters would ever form —
consistent with the divergence only showing up at 1024px+ in Phase A/the
original gap measurement, never at the ≤600px scale the byte-exact corpus
covers.

Measured impact, matching A3's ~42 KB / 10.9% estimate almost exactly:

| corpus image | before | after | Δ |
|---|---|---|---|
| recomp_420 (transcode) | 539,619 | 498,411 | −7.6%, closes 49% of the gap to the e4/e7 plateau (456,104) |
| recomp_444 (transcode) | 675,702 | 624,139 | −7.6%, closes 48% of the gap to plateau (568,375) |
| flower | 477,792 | 438,987 | −8.1% |
| gradient | 17,165 | 16,068 | −6.4% |
| hopper | 8,413 | 8,014 | −4.7% |
| macan | 33,303 | 31,811 | −4.5% |

Gates run: djxl decodes every output; decoded pixels' ssimulacra2 against
the corpus source is unchanged to the measured decimal on every image
checked (gradient, hopper, macan, flower) — confirms serialization altered
nothing but bits spent, as required.

Remaining transcode gap (~42–56 KB) is the context-assignment item still
queued below — libjxl's block-context map for JPEG transcode, not just
wider clustering of ours.

### Scoped: JPEG-transcode block context map (2026-08-08)

Larger than the plan's original one-line estimate. Traced at the source
(`enc_frame.cc`'s `ComputeJPEGTranscodingData`, ~1071–1116): full libjxl
buckets each block into up to 8 luma-DC-value quantiles
(`num_thresholds = clamp(log2(total_dc_luma) − log2(Σ quant-table values)
− 7, 1, 7)`, walking the DC histogram to place thresholds at even
population splits), then derives a per-block **AC context category** from
{channel × AC-strategy-order × DC-bucket} — up to 16 categories, signaled
per image via a dedicated wire section (`EncodeBlockCtxMap`, called
separately from the entropy code's own context-map writer at
`enc_frame.cc:1246`).

This is *not* how DC values themselves get coded — that stays through the
modular DC image (`AddVarDCTDC(..., jpeg_transcode: true)`), architecture
unchanged from what tiny already does and our port already matches. It's
an additional, adaptive input to **AC** context selection, on top of what
`ACContext.blockContext(channel:acStrategyCode:)` already computes.

The gap to the plan's original estimate: our port has never emitted a
non-trivial block context map at all. `ACContext`'s `numBlockCategories =
4` is a fixed constant (tiny's design — channel-only, no per-image
adaptation), and nothing in `Sources/JXLEncoder` writes the wire section
that would signal something richer. So this item is two things bundled
together, not one: (1) the DC-threshold algorithm above, JPEG-transcode
specific, and (2) a wire-format section our port has zero prior
implementation of — decoders (ImageIO, djxl) already support it, since
it's spec-required and every other real encoder emits it; only our
encoder side is missing. Sizing (2) needs a source read of
`EncodeBlockCtxMap`'s actual serialization before estimating effort
honestly — not done yet.

**Sized (2026-08-08).** `enc_context_map.cc`'s `EncodeBlockCtxMap` (36
lines) + `EncodeContextMap` (105 lines) is smaller than feared: the
general routine (simple/full fallback, entropy-coded small-int array) is
close to what `EntropyCodeWriter.writeContextMap` already does for the
token-level context map — this is the same wire concept applied to a
different array, not a new one. The formula is now fully pinned:
`num_thresholds = clamp(⌈log₂(total_dc_luma)⌉ − ⌈log₂(qt[1..5] sum)⌉ − 7,
1, 7)`, where `qt[1..5]` are the JPEG's own luma quant table's first five
transposed AC entries — data our parser already extracts. Thresholds are
placed at even population splits of the luma DC value histogram; chroma
channels get zero thresholds of their own and derive context from the
co-located luma bucket (`i/2`). `kNumOrders = 13` (AC-strategy-order
buckets) means the transmitted `ctx_map` array is sized `3 × 13 ×
num_dc_ctxs`, but transcode is always DCT8 (order 0), so only ~24 of up to
~312 entries are ever meaningful — the array shape must still match what
the decoder derives from the signaled counts, so the padding is
transmitted (cheaply, given move-to-front + entropy coding), not
implementation complexity.

The real cost is architectural, not the wire section: **this requires a
global pre-pass**. `ACGroupEncoder.encodeJPEG` currently extracts each
block's DC value and tokenizes its AC coefficients in the same pass, group
by group (`Sources/JXLEncoder/ACGroupEncoder.swift:290`-ish). But
threshold placement needs the *whole image's* luma DC histogram before any
block can be assigned a bucket — a genuine two-pass requirement the
current single-pass group driver doesn't have. Scope: a DC-only pre-pass
over every AC group (reusing the existing DC-extraction logic, skipping
tokenization) to build the histogram and compute thresholds, then the
existing group pass looks up each block's bucket during tokenization.

### Landed (2026-08-08)

Implemented as designed: a parallel module (`JPEGBlockContextMap.swift`,
`AdaptiveACContext`) rather than parameterizing `ACContext` — the pixel
path and the JPEG static-table path (`optimizeCodes: false`, still
actively tested) are byte-for-byte untouched; the adaptive scheme only
applies when `optimizeCodes: true`. `EntropyCodeWriter.writeContextMap`
was refactored (pure signature change, verified behavior-preserving) to
share its array-writing machinery with the new block-context-map section,
matching how full libjxl's own `EncodeContextMap` serves both callers.

Two source-verification catches worth recording, since both would have
been silent wrong-pixel bugs if assumed instead of checked:
`BlockCtxMap::Context`'s channel-to-slot permutation (`c<2 ? c^1 : 2`) —
my first draft indexed by raw channel — and confirming every channel's
context at a block position reads the *same* luma-derived DC bucket
(`row_qdc[bx]`, indexed by the full-resolution position, not each
channel's own subsampled one).

Gated per the plan: unit tests for the threshold-placement algorithm in
isolation (5 hand-computed cases, including the `>7` clamp and the exact
channel-slot permutation) before any wiring; full suite green throughout,
including the two `optimizeCodes: false` tests that would have caught a
leak into the static path; a new permanent test
(`blockContextMapIsAdaptive`) asserting the map is genuinely non-trivial
on the existing 2200px checkerboard fixture — pixel fidelity alone
wouldn't have caught a regression to a degenerate map, since a trivial
one still decodes correctly, just larger.

**Measured impact is much smaller than A3's estimate — and that's a
correction to record, not a bug.** A3 attributed ~30 KB of the 83.5 KB
transcode gap to "libjxl's richer context definitions, coefficient
reordering, DC modular modeling, signaling" as one bundled residual. This
item is confirmed working (real photos: 4 thresholds, 11 categories;
checkerboard2200: 6 thresholds, 15 categories — verified non-trivial, not
a no-op) but recovers only ~1.1–2.3 KB on the two real transcodes
(497,273 / 621,867 bytes, down from 498,411 / 624,139). The bundled
estimate over-attributed to this specific piece; coefficient reordering
(still unstarted, below) is now the more likely holder of most of the
remaining ~40–54 KB, not block-context-map. Re-attribute once reordering
lands, rather than assume.

### ANS: landed (2026-08-08, fixed 2026-08-24)

Traced fully to source before implementing: `InitAliasTable`
(`ans_common.cc`, ~110 lines, ported verbatim — zero tolerance, since it's
never transmitted and both sides must reconstruct it identically),
`ANSBuildInfoTable` (inverts it into a per-symbol `reverseMap`),
`ANSCoder::PutSymbol` (the rANS state recursion — plain division
substituted for the reciprocal-multiplication trick, which is a pure
perf optimization equivalent to the division it replaces), and
`WriteTokens`' reverse-order encode loop with its bit-chunk accumulator
(matches our own `BitWriter.maxBitsPerCall = 56`, the same constraint
libjxl's own writer has, for the same shift-overflow reason).

Two deliberate simplifications, both justified by the plan's own
non-goals (byte-exactness against cjxl is explicitly not a gate):
`RebalanceHistogram`'s greedy bin-by-bin size search over a precomputed
12x4096 allowed-counts table is replaced with standard largest-remainder
rounding to full precision (real libjxl's own `shift = ANS_LOG_TAB_SIZE`
case, not an invented one — larger headers, identical wire *shape*).
`ANSHistogramWriter` ports `Encode`'s RLE + static-Huffman bit-width
signaling faithfully, since that part *is* wire-format-required, not a
size optimization — `omit_pos` in particular is load-bearing (the
decoder identifies the omitted symbol by which has the largest
transmitted bit-width, not by an explicit flag).

Scoped to AC sections only, not DC: `DCGroupEncoder.write` interleaves
raw header bits with tokens (`writeRaw`, then tokens, then `writeRaw`
again, then more tokens), which ANS cannot split mid-stream since it
needs a section's whole token list up front to encode in reverse. Grepped
confirmed AC sections are pure token streams with no such interleaving.
This also happens to align with where the size win lives — DC's own
coder-loss was 2-3%, AC's 10.9%, per Phase A's split.

Wired end to end — `EntropyCode` gained an `ansInfoTables` field,
`EntropyCodeWriter.write` branches on it (`use_prefix_code` bit + either
path), `SectionWriter` gained `flushANS`, `SectionOptimizer.optimize`
gained `allowANS` (only ever true for the AC call sites) and real
libjxl's own `total_tokens < 100` threshold for preferring prefix
(`enc_ans.cc`) — small sections stay prefix-coded exactly as before,
unaffected by ANS being available at all.

**Result: decode succeeds but produces wrong pixels (mean error ~200,
against a <2.5 gate) on every case where ANS actually engaged** —
consistent, not intermittent, across every fixture tested. The alias
table is independently verified (hand-traced 75/25 rebalancing case,
full-partition invariant over a 5-symbol distribution, both passing as
unit tests with no pipeline involved) and the static-table
(`optimizeCodes: false`) and small-fixture prefix paths remain fully
green throughout, which together isolate the bug to the histogram
signaling or the token writer specifically, not a broader regression —
but the specific defect was not found by re-reading against source a
second and third time.

**Found the defect by diffing `EncodeUintConfig` (`enc_ans.cc`) line by
line against `PrefixCodeWriter.writeUintConfigs`**, not by the suggested
round-trip diagnostic — the histogram signaling and token writer were both
already correct. The bug was one level up: `writeUintConfigs` hardcoded
the *bit widths* used to signal each histogram's hybrid-uint config
(`write(4, splitExponent)`, `write(3, msbInToken)`, `write(2, lsbInToken)`)
as constants. Those widths are only correct for the prefix path, where
`log_alpha_size` is pinned to `PREFIX_MAX_BITS = 15`
(`CeilLog2Nonzero(15+1) = 4`, etc.). Real libjxl derives them from
whatever `log_alpha_size` the code actually uses —
`CeilLog2Nonzero(log_alpha_size + 1)` and so on — and ANS signals a much
narrower `log_alpha_size` (6, for this port's fixed 64-symbol alphabet:
`CeilLog2Nonzero(6+1) = 3`, one bit short of the hardcoded value). Every
ANS-coded histogram's config header was misaligned by one bit, which
desynced every bit read after it — the histogram signaling and the entire
token stream — while still parsing as *something*, hence "decodes, wrong
pixels" rather than an outright failure. Fixed by giving
`writeUintConfigs` an explicit `logAlphaSize` parameter and computing the
three field widths from it (`ceilLog2Nonzero`, added next to the
existing `floorLog2Nonzero`); the prefix call site now passes
`prefixMaxBits = 15` explicitly instead of relying on hardcoded widths
that happened to match it.

**Verified**: full suite green (37 tests/6 suites), including the
49-case optimized-photo suite that round-trips through real `djxl` and
ImageIO at every distance. Independently re-verified outside the test
suite: all 6 real-photo corpus images (`bliznaca`, `flower`, `gradient`,
`hopper`, `macan`, `riaphoto`) encode with ANS engaged (2–46 clusters,
coder-loss now 1.7–15.2% vs. Phase A's 10.9% AC estimate — the low end is
where ANS actually helps; `gradient`'s single-cluster AC histogram has no
loss to speak of), decode cleanly through the debug `djxl` build
("Decoded to pixels"), and land within 0.5–2.6 mean absolute error per
channel against source (max per-channel error 7–75) — ordinary lossy
error at distance 1.0, nothing like the ~200 mean error the bug produced.
Size impact on this corpus is modest (flower −2.6%, macan −3.7%,
bliznaca/hopper/riaphoto −0.8 to −1.8%, gradient +0.4%), consistent with
the largest-remainder-rounding simplification documented above trading
some of libjxl's own header-size optimization away for simplicity.

`allowANS: true` at all three `SectionOptimizer.optimize` AC call sites
in `Encoder.swift`.

### Landed: coefficient reordering (2026-08-24)

Confirmed active at the named target, not a speculative add: `-e N` maps to
`SpeedTier(10 - N)` (`encode.cc`), so `-e 4` is `SpeedTier::kCheetah` (6) —
whose own source comment reads "Turns on clustering and enables coefficient
reordering." The gate that disables it (`speed >= kFalcon`, i.e. `-e <= 3`)
doesn't apply at e4. It also only activates past a size floor (frames
narrower than 5 blocks on both axes keep the default order), so tiny fixtures
are unaffected — consistent with everything else in this port.

What it does: `TokenizeCoefficients` reads each AC coefficient as
`block[order[k]]` instead of `block[coeffOrder[k]]` (`ACTokenizer`'s existing
fixed zig-zag table) — a per-frame, per-channel permutation of the scan
order, computed from the frame's own zero/nonzero statistics per coefficient
position (positions that are more often nonzero move earlier), then
transmitted as a Lehmer (factorial-base) code so a near-identity permutation
costs almost nothing.

Porting surface, fully traced against `enc_coeff_order.cc` (334 lines),
`coeff_order.cc`/`.h` (220 lines) and `lehmer_code.h` (85 lines), narrowed
by DCT8-only content (one order bucket, not the 13 the general format
supports):

- **Natural order is free** — `ComputeNaturalCoeffOrder`'s output for an
  8x8, single-covered-block transform is, byte for byte, `ACTokenizer.
  coeffOrder` (verified by running the reference's index arithmetic in
  isolation and diffing). The inverse LUT this feature also needs is a
  60-second derivation from the same table, not a second port.
- **Lehmer code** (`ComputeLehmerCode`, Fenwick-tree factorial-base
  encoding) — encode direction only, no decoder needed; ported verbatim,
  no simplification available or needed.
- **`CoeffOrderContext`** reduces, for our fixed alphabet, to
  `val == 0 ? 0 : min(floorLog2Nonzero(val) + 1, 7)` — traced from
  `HybridUintConfig(0,0,0).Encode`'s general formula, not reimplemented
  generically.
- **Wire header**: `used_orders` is a `U32Enc(Val(0x5F), Val(0x13), Val(0),
  Bits(13))` selector field. With one order bucket the value is only ever 0
  or 1, so this is a 6-line dedicated writer (2-bit selector + optional 13
  raw bits), not a general `U32Enc` port — same scoping call already made
  for `JPEGBlockContextMap`'s `ThresholdCoder`.
- **Permutation tokens** get their own small entropy code
  (`kPermutationContexts = 8`), written directly (always prefix, like
  `writeContextMapEntries`) rather than routed through the ANS-eligible
  path — the token count here (≤63 per channel) makes the wire-size
  difference a rounding error, and it avoids adding a second ANS call site
  to reason about for no measurable gain.

**One deliberate simplification**: `ComputeCoeffOrder`'s zero-counting
samples only half the frame's blocks at this speed tier, via a seeded
xorshift128+ PRNG, purely as a speed optimisation. Full-frame sampling
(no PRNG state to port, strictly better statistics, and free — the
counting pass is cheap next to the DCT/quantize work it rides alongside)
is the obvious substitution, justified the same way as ANS's
`RebalanceHistogram` skip: cjxl byte-exactness is a non-goal, and
full-sample is a real, valid case of the same algorithm, not an invented
one.

**Structural consequence — the real cost of this feature**: the order is
one value per frame, written once in the AC-global section, before any AC
group's tokens. Every AC group needs it before it can tokenize, so
`Encoder.swift`'s single-pass-per-group flow (compute coefficients, then
immediately tokenize them, per group, concurrently) doesn't fit anymore.
Splits into three passes: (1) compute + quantize every group's AC
coefficients for the whole frame, materializing them (matches real
libjxl's own `enc_state.coeffs` — considered and rejected recomputing
DCT+quantize a second time instead to avoid the buffer, but caching the
padded XYB needed to make that cheap costs the same 12 bytes/pixel as just
caching the quantized coefficients directly, so recomputing buys nothing
and adds a second code path to keep in sync); (2) accumulate zero counts
across all of it, compute the order, write the coefficient-order section;
(3) tokenize every group's already-computed coefficients using that order.
Applies to both the pixel path and JPEG transcode (both produce DCT8 AC
coefficients through the same `TokenizeCoefficients` shape in the
reference), so both `Encoder.swift` AC drivers and `ACGroupEncoder` need
the split and the `order` parameter threaded through. Landed as
`ACGroupEncoder.computeGroup` (compute only, was `encode`) +
`.tokenizeGroup` (tokenize only, new) for the pixel path;
`.encodeJPEG` keeps its single pass unchanged (a JPEG's coefficients are
already fully parsed, so only a new read-only `countZerosJPEG` sweep is
needed ahead of it, not a compute/tokenize split).

**Found a real bug via the debug `djxl` build**: first attempt decoded to
valid-looking-but-wrong pixels on real-photo JPEG fixtures specifically —
the exact same failure shape as the ANS bug earlier this session, and
diagnosed the same way. Debug `djxl` gave a named failure this time,
though: `lib/jxl/dec_context_map.cc:87: JXL_FAILURE: Invalid context map`,
inside `DecodeCoeffOrders`. Every other caller of `EntropyCodeWriter.write`
in this codebase (`ContextTree.write`, `writeDCGlobal`, `writeACGlobal`)
writes an explicit `no lz77` bit immediately before calling it — that bit
covers `BuildAndEncodeHistograms`'s own `Bundle::Write(codes->lz77, ...)`
call in the reference, which sits *inside* the histogram-building routine
`EntropyCodeWriter.write` corresponds to, but isn't written by
`EntropyCodeWriter.write` itself — every caller writes it separately by
convention. `CoeffOrder.write` was the one caller that forgot to, which
desynced the context-map reader for the small permutation-token histogram
specifically (the main AC/DC histograms all have existing callers that
already got this right). One-line fix.

**Verified**: full suite green (37 tests/6 suites) — including every
previously-failing case (all `hopper_*` JPEG-photo fixtures across the
full distance range, and the multi-group subsampled JPEG recompression
test). Independently re-verified against the real-photo corpus: all 6
images still decode cleanly via debug `djxl`, and — as expected for a pure
entropy-layer change — mean absolute pixel error against source is
*identical* to the pre-reordering (ANS-only) measurement for every image,
confirming reordering changes bits, not decoded values. Size impact on
top of ANS is small either direction (bliznaca −0.3%, flower −0.4%, macan
−0.3%, riaphoto −0.1%, gradient unchanged, hopper *+0.9%* — the 200×200
image, where the permutation's own transmission cost outweighs the
entropy saving) — real libjxl has no cost/benefit check here either, it
customizes whenever the size floor is met, so this small regression on
tiny images is the reference's own behaviour, not a defect in the port.

### Phase B code review (2026-08-24)

An 8-angle review (line-by-line, removed-behaviour, cross-file trace, reuse,
simplification, efficiency, altitude, conventions) over the full Phase B diff
(clustering through coefficient reordering), each candidate independently
verified. 10 findings survived; 9 landed, all behaviour-preserving (full
suite green, real-corpus `djxl` decode unchanged):

- Peak memory: the pixel path's compute-then-tokenize split (needed so the
  frame-global coefficient order is known before any group tokenizes) was
  holding every group's coefficients in memory through the whole tokenize
  pass — measured at 22–41% of this project's own documented peak-RSS
  budget at 2/12/48 MP. Now drained/cleared as tokenization consumes them.
- Two more instances of "ANS/prefix inconsistency enforced only by a runtime
  crash, not the type system" — the same *class* of bug as the ANS and
  CoeffOrder bugs found earlier in Phase B, just not live: `write(token:
  code:)` now preconditions against an ANS-carrying code, and `allowANS`
  is derived from whether a section actually staged raw bits, not just
  asserted by the caller.
- `ANSConstants.logAlphaSize` now derives from `StaticEntropyCodes.
  alphabetSize` instead of a hand-pinned literal that happened to agree.
- `computeGroup`/`tokenizeGroup`'s flat-index formula, previously written
  out twice and kept in sync only by a comment, now shares one function.
- `SectionOptimizer.optimize` no longer builds real Huffman trees for
  sections that end up using ANS instead (the built-but-discarded prefix
  codes `EntropyCode.ansInfoTables`'s doc comment already called out) —
  except when `--entropy-report` is active, which still needs them.
- `AdaptiveACContext` (a hand-duplicate of `ACContext`'s two formulas for a
  parameterised category count) is gone; `ACContext` itself now takes an
  optional `numCategories`.

One finding — large adaptive-block-context-map JPEG transcodes always
signalling their own context map as prefix, even well past the same
`total_tokens < 100` ANS threshold used everywhere else — needed a real fix,
not a one-liner: the shared context-map writer also serves `.staticAC`/
`.staticDC` (1980/45 entries, must stay byte-exact against libjxl-tiny
forever, which has no ANS at all), so entry count alone can't gate ANS
eligibility. First attempt gated on size alone and broke that byte-exact
gate immediately (caught by the existing test suite, not by hand). Fixed
properly: `allowANS` threaded explicitly from `optimizeCodes` through
`writeDCGlobal`/`writeACGlobal` → `EntropyCodeWriter.write`/
`writeContextMap` → `writeContextMapEntries`, `.staticAC`/`.staticDC` never
opt in (`optimizeCodes == false` there by construction), `JPEGBlockContextMap`'s
own map always does (no static counterpart to protect). Verified: full
suite green, and a measured (if modest) size win on the JPEG-recompression
corpus fixtures that actually exercise it (recomp_420 −18 B, recomp_444
−44 B) — consistent with the ANS-vs-prefix gains seen elsewhere in Phase B,
where this port's simplified always-full-precision histogram normalisation
trades away some of libjxl's own header-size search.

## Phase C — pixel-path alignment to the named command

In order: quant calibration (uniform field `0.79/d`, global scale mapping —
including the AdaptiveQuant deletion if A2 confirms), CfL-default
alignment check (e4 uses the default correlation map; we already emit
defaults — verify byte-level agreement). Gaborish and EPF are not rung-1
work — they are off by default at e4 (A1), so there is nothing to port
until a later rung enables them (see "Growing past e4").

Gate per stage: corpus ssimulacra2 and size move *toward* the named
command's numbers, decode gates pass. End-state gate: within the corridor
of the named command on every corpus image, both axes.

### Quant calibration: resolved by source, not by measurement (2026-08-24)

The AdaptiveQuant deletion question A2 deferred is resolved: the project
follows what the reference configuration actually does, not whichever
choice measures better. `cjxl -e4` doesn't run adaptive quantization, so
neither do we — full stop, no re-measurement needed to decide it.

Traced against `enc_heuristics.cc` (the actual call site, not just
`enc_adaptive_quantization.cc` in isolation): `InitialQuantField` — the
adaptive map — is only called when `speed_tier <= kHare`. `-e4` is
`kCheetah` (6, per the `SpeedTier(10 - N)` mapping already established
for coefficient reordering), which is `> kHare` (5), so e4 takes the
*other* branch: `q = 0.79 / distance`, filled uniformly, then
`quantizer.ComputeGlobalScaleAndQuant(quant_dc, q, 0)` — the `0` is
`quant_median_absd`, explicit because a uniform field has no deviation.

Two further findings narrow this to a small, precise change rather than a
rewrite:

- **`AdjustQuantField` (runs unconditionally, even in the uniform branch)
  is a no-op for DCT8-only content.** It replaces each AC-strategy block's
  quant values with a max/mean blend over `covered_blocks_x/y`; for a
  1×1-block strategy that's `max(single value) → itself`, unconditionally
  (the blend only applies when `covered_blocks_x*y >= 4`). Nothing to
  port — this port's own AC-strategy-search absence already made it moot.
- **`DistanceParams`'s `globalScale`/`scale`/`quantDC` formulas already
  match `Quantizer::ComputeGlobalScaleAndQuant`'s shape exactly** —
  `RecomputeFromGlobalScale`'s `global_scale_float_`/`inv_global_scale_`
  line up term for term with `self.scale`/`inverseScale`. What doesn't
  match is the *constants* feeding them: `DistanceParams` was built
  against libjxl-tiny's own `QuantDC`/`ComputeDistanceParams`, which use
  different literals than full libjxl's `InitialQuantDC`/uniform branch —
  `acQuant` (0.8 vs the uniform branch's `0.79`) and `quantDC`'s own
  `dcMul`/`dcQuantPow`/`dcQuant` (2.9/0.57/1.12 vs `kDcMul`/`kDcQuantPow`/
  `kDcQuant` = 0.3/0.83/1.095924047623553) are a real, independent
  discrepancy from tiny's own divergence — not something the AdaptiveQuant
  deletion alone would have caught.

Scope: swap `AdaptiveQuant`/`AdaptiveQuantTile`'s per-tile computation
(`computeMask`, `hfModulation`, `colorModulation`, `gammaModulation`,
`fuzzyErosion`, `perBlockModulations` — the whole NEON-bit-exact-reproduction
apparatus) for a single scalar filled uniformly across the quant field;
`AdaptiveQuantPipeline.toXYB` stays (XYB is unrelated to quantization).
`AdaptiveQuantPipeline.quantField`'s whole-image orchestrator has no
caller outside its own test (`Encoder.computeACGroup` already inlines
the per-group version) — goes with the rest.

**Landed (2026-08-24).** `DistanceParams` gained `uniformQuant: UInt8`
(the single per-block value every AC block now gets) and had its
`acQuant`/`quantDC` constants retargeted from libjxl-tiny's own literals
to full libjxl's — verified bit-for-bit against a standalone C++
reproduction of `InitialQuantDC`/`Quantizer::ComputeGlobalScaleAndQuant`/
`ClampVal`, not hand-derived, the same rigor the original tiny-reference
table used. `AdaptiveQuant.swift`, `AdaptiveQuantTile.swift`, and
`AdaptiveQuantPipeline.quantField` are deleted; `Encoder.computeACGroup`
fills the quant field with `params.uniformQuant` directly, no per-tile
loop. The two whole-file byte-exact-vs-tiny gates this necessarily broke
(`EncoderTests.singleGroup`/`multiGroup`) are retired to structural
checks — real decode-correctness coverage lives in the Apple target's
existing real-photo/multi-distance suites, which stayed green throughout
unchanged.

Verified against real `cjxl -e4` output (not just the port's own
before/after) on the full corpus: 5 of 6 real photos now land within
0.4–2.8% of e4's actual size (bliznaca +2.4%, flower +0.4%, hopper +1.1%,
macan +2.5%, riaphoto +2.8%) — down from Phase A's measured 9–35% gap at
matched distance, and squarely inside the plan's own corridor gate.
Quality improved on every image (mean absolute pixel error dropped
15–43%), consistent with a uniform field being more conservative than an
under-calibrated adaptive one. `gradient` (the synthetic smooth-content
fixture) is unchanged at ~2x e4's size — expected, not a regression: this
is Phase A's own previously-diagnosed, separately-tracked DC-modular-
coding gap on smooth content, not something quant-field calibration
touches.

### CfL-default alignment check: landed, plus three follow-on gaps found (2026-08-24)

Traced against source, not assumed, per the standing rule (§ above). Also
closed a version-skew risk this session had been carrying since Phase A:
the local `libjxl-full` checkout is `196a43d`, "Bump version (to 0.13.0)"
— fetching the actual `v0.12.0` tag and diffing shows that commit touches
*only* CI/build/changelog files, zero lines under `lib/jxl/`. Every
source read this whole session, including the quant-calibration
constants, is confirmed against the real pinned reference version, not
an assumed-compatible dev tree.

**Result: the pixel path already matched, verified rather than assumed.**
`-e 4`'s two `CfLHeuristics` gates (`speed_tier <= kSquirrel`,
`speed_tier <= kHare`) are both stricter than `kCheetah`, so the pixel
path never computes a non-default color-correlation map — full stop, no
unconditional path touches it either (checked, the way `AdjustQuantField`
turned out to be an unconditional no-op for quant calibration). What's on
the wire is exactly the reference's own default `ColorCorrelation`, and
the port's AC/DC factors (`xFactor=0`, `bFactor=1`, `dcCflFactor`) already
equal it — coincidentally, not by design: they're libjxl-tiny's own
`OPTIMIZE_CHROMA_FROM_LUMA=0` ablation literals, which happen to be
numerically identical to full libjxl's *default* map. Landed:
`FrameAssembly.writeColorCorrelationDC` extracted so the invariant is
testable in isolation; three new tests pin the actual bits/factors
(previously covered only indirectly, by "djxl decodes it"); comments
across `ACGroupEncoder.swift`, `DCGroupEncoder.swift`, `Geometry.swift`
corrected from "CfL dropped/off by default" to "matches e4's own
default," since the wrong mental model, not the numbers, was the actual
bug risk here.

**Three real gaps found while tracing, filed separately (not this rung's
scope — bundling would repeat the two-things-in-one-item problem the
block-context-map item already had to unwind):**

- **`force_cfl_jpeg_recompression` defaults to `true`** (`enc_params.h`)
  and applies fixed-point chroma-from-luma to 4:4:4 three-component JPEG
  transcodes with no speed-tier gate — the port's own comment claimed the
  opposite ("off by default, out of scope"), the same class of
  never-checked-against-source assumption the `acQuant` bug was. Measured
  against real `cjxl -e4` (plain file-size comparison, not the fuller
  instrumented-decoder CfL-map dump the item originally scoped — that
  would isolate this feature's contribution cleanly; this doesn't):
  `recomp_420` (4:2:0, unaffected — `Is444()` false) sits 6.6% over e4;
  `recomp_444` (4:4:4, affected) sits 7.3% over. Both reference (e4)
  sizes match this doc's earlier transcode table exactly; the port's own
  sizes are lower than that table's because Phase B's entropy work landed
  since — so the gap narrowed from ~9.3–9.8% to ~6.6–7.3% for reasons
  unrelated to CfL. The ~0.7-point difference *between* the two current
  gaps is at best a weak, confounded signal for what this specific
  feature might be worth (4:2:0 and 4:4:4 differ in other ways too, not
  just this) — not a measurement to size the work by. Coefficient-
  exactness would survive porting it (the decoder's inverse is
  bit-identical integer arithmetic per the reference source), but it's
  real work: a per-color-tile correlation search plus fixed-point
  application, sized at roughly `enc_frame.cc`'s
  `FindCorrelation`/application code (~150 lines), and the first non-zero
  input the port's cmap-plane gradient predictor will ever see.
- **`FindBestBlockEntropyModel` runs at e4 on the pixel path** (gate:
  `speed_tier < kFalcon`, true for kCheetah) and the port has no
  equivalent — it still writes the fixed compact block-context map on the
  pixel path. Confirmed structural, not hypothetical: for real photos
  ≳256×256px the ACS-order axis of the reference's own block-context-map
  computation goes genuinely non-default. Blocked on AC-strategy support,
  which this DCT8-only port doesn't have — may not be closable without a
  much larger port, only approximable.
- **EPF sharpness is transcode-only wrong** (port writes `4` always;
  reference's transcode path is `FillImage(0, ...)`, unconditional). Bits
  only — EPF is off at e4 so the value never drives filtering — but a
  one-line fix worth taking whenever the transcode path is next touched.

## Phase D — close the loop (2026-08-27)

The downstream app-integration decision this whole retargeting effort (issue
#2) exists to inform was parked on two tables, measured before Phase A
against `cjxl` at its own default effort (7), not the pinned `-e 4`. Both are
re-measured here against the named command, on the real `cjxl -e 4`/`-e 7`
binaries (v0.12.0), not `libjxl-tiny`. `-e 7` is kept as a second column for
continuity with the older numbers and because it's the configuration the
integration decision would actually be trading away — `-e 4` remains the
project's own target and the corridor gate.

**Pixel path, `distance = 1.0`, five real photographs:**

| photo | ours | `-e 4` | `-e 7` | ours vs. `-e 4` |
|---|---|---|---|---|
| hopper | 10,418 B / 89.72 | 10,307 B / 89.82 | 10,002 B / 90.63 | +1.08% / −0.10 |
| flower | 498,677 B / 87.42 | 496,748 B / 87.68 | 486,257 B / 88.86 | +0.39% / −0.26 |
| macan | 46,033 B / 84.49 | 44,913 B / 85.17 | 41,862 B / 83.50 | +2.49% / −0.68 |
| riaphoto | 27,985 B / 88.62 | 27,234 B / 89.19 | 24,125 B / 90.32 | +2.76% / −0.57 |
| bliznaca | 41,859 B / 87.74 | 40,888 B / 88.21 | 40,711 B / 88.76 | +2.37% / −0.48 |

(bytes / ssimulacra2.) Every photo lands within 0.4–2.8% of `-e 4`'s size and
within 0.7 ssimulacra2 points of its quality — on macan, ours actually beats
`-e 7` (84.49 vs. 83.50), which the reference columns are not even monotonic
in effort on. This is the first ssimulacra2 measurement of the encoder since
Phase C; Phase C's own gate was mean absolute pixel error, not this metric,
so this isn't a re-confirmation of a prior number — it's the first one taken.

`gradient` (the synthetic smooth-content fixture, excluded above because it
was never part of the original comparison) remains the one real outlier:
16,165 B against `-e 4`'s 8,214 B, a ~2x gap unrelated to this phase's
measurement — it's the DC-modular-coding weakness on skewed distributions
this document's "What the measurements overturned" section and Phase A
result A3 already track, not something either quant calibration or CfL
alignment touches.

Reference columns are plain `cjxl -e 4` / `-e 7`, no forced flags — confirmed
byte-identical to this document's earlier `--gaborish=0 --epf=1` table
("The named target — rung 1" section): that combination is a pure no-op at
this speed tier. Gaborish turns on by default at `kHare` and slower; `-e 4`
is `kCheetah`, strictly faster than `kHare`, so gaborish is already off there
with no flag needed.

**JPEG recompression, lossless both sides:**

| source | ours | `-e 4` | `-e 7` |
|---|---|---|---|
| 4:2:0, q85 | 486,422 B | 456,104 B (+6.7%) | 456,100 B |
| 4:4:4, q85 | 609,787 B | 568,375 B (+7.3%) | 568,369 B |

The reference plateau is `e3 = e4 = e5 = e6`; `e7` differs by 4–6 bytes and
is not part of it. `-j 1` output is container-wrapped and carries
reconstruction data (`jbrd`) that `recompressJPEG` now writes too, though the bare `encodeJPEG` codestream does not — 536 bytes
for these two files specifically; real-world JPEGs carrying EXIF/ICC metadata
add more via a `brob` box, so this isn't a fixed per-file constant to
generalize from.

The measured configuration throughout is `main`. The retargeting work this
phase closes the loop on (Phases A–C) ships as this repository's next
release; the app-integration decision itself, and its own release-sequencing
constraints on the consuming side, are tracked and decided outside this
repository.

## API surface

The public entry points (`distance:` on `JXLEncoderApple.encode`) are
unaffected — distance stays continuous, chosen by the caller, and is
orthogonal to which rung is implemented. Effort is not: it becomes a
closed enum, one case per rung actually implemented, each documented as
the literal `cjxl` invocation it reproduces:

```swift
public enum Effort: Int, Sendable {
    /// ≡ `cjxl -e 4` (default gaborish/EPF: off)
    case e4 = 4
}
```

No range validation, no clamping — an effort not yet implemented is a
compile error (the case doesn't exist) or, for a caller passing a
non-static value, a thrown `unsupportedEffort` naming what's supported.
Silently substituting a lower rung for a requested one hides a real budget
mismatch from the caller; this project's repeated failure mode has been
believing an unverified number, not a caller getting an explicit error.
Adding `case e5` later is purely additive.

## Growing past e4

Rung 1 is not a destination. Once e4's gates pass, the next rung is e5 —
its own named command (`cjxl -e 5 ...`), its own phased plan following this
same shape (bound the work, port, gate, close the loop), and its own entry
in this document. e5 is where the adaptive quant field, gaborish, EPF, and
richer AC-strategy heuristics actually enter scope; e6 adds error
diffusion; e7 adds patches/dots/splines. Each rung is implemented because
it's the next `-e N`, not because it beats a prior rung's output — that
framing produced the gaborish detour in Phase A and is retired as a
decision criterion for good. The growth path is the implementation surface
converging on full libjxl, rung by rung, for as long as it's worth the
engineering cost — not a fixed stopping point chosen now.

## Interim honesty

While B and C land, the tree is transitionally a hybrid (ANS with tiny's
quant calibration, etc.). That is unavoidable mid-port and is not the end
state; the end state is the named command, and stages land in an order
that keeps every intermediate decodable and gated. Byte-exact-vs-tiny gates
are retired stage by stage as each stage is retargeted, not wholesale.

2026-11-26: the `optimizeCodes` parameter and its `optimizeCodes: false` (libjxl-tiny static-code) path were removed; every encode builds per-image codes.

## Scope-document changes — landed in Phase D, not Phase B as originally planned

README, NOTICE.md, and CONTRIBUTING.md all named libjxl-tiny as the sole
reference, or scoped full libjxl's involvement to only the JPEG recompression
path; all three needed correction, not just the naming. This item was slated
to land with Phase B but didn't — it only became a concrete problem in Phase
D, when NOTICE.md turned out to still list `AdaptiveQuant`/`AdaptiveQuantTile`
as ported modules after Phase C had deleted both files, and eight further
modules from Phase B/C's entropy and quantization work (`ANSCoder` and
friends, `CoeffOrder`, `DistanceParams`'s retargeted constants) turned out to
have no attribution entry naming full libjxl as their source at all.
README's Development/Scope/License sections and CONTRIBUTING's Scope section
asserted flatly that every stage is gated byte-for-byte against `cjxl_tiny` —
true for stages not yet retargeted, false for entropy coding, quantization
calibration, and chroma-from-luma, which gate against the pinned `cjxl -e 4`
binary instead. All four documents now state which gate applies to which
kind of stage, rather than one blanket claim. Upstream license text is
byte-identical between the two repos (verified by diff, 2026-08-08); LICENSE
is unchanged. The "no novel contributions" statement survives — implementing
a subset of a named upstream configuration invents nothing.

## Non-goals (for this rung)

Everything e4 does not do — variable block sizes and AC-strategy search,
the adaptive quant field, error diffusion, patches/dots/splines, gaborish,
EPF, butteraugli iteration — is out of scope for *this* rung, not excluded
from the project. Each is a later rung's work item; see "Growing past e4."
Standing non-goals regardless of rung: progressive passes, animation, HDR,
modular mode beyond the existing DC/alpha uses, and byte-exactness against
cjxl itself (full libjxl is SIMD/threading-nondeterministic — gates are
decode-exactness, corridors, and metrics, at every rung).
