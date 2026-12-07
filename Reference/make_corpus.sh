#!/usr/bin/env bash
# Regenerates the gap-measurement corpus.
#
# Five real photos, one synthetic gradient, and two real JPEGs for the
# recompression path. Inputs are libjxl's pinned testdata ($LIBJXL_DIR/testdata,
# checked out by fetch-libjxl.sh and verified against libjxl.pin before anything
# is written) plus the git-tracked hopper_444.jpg. Every image is redrawn
# through CoreGraphics, so this runs on macOS only and the PNG bytes depend on
# the host's colour management: the inputs are pinned, the outputs are not
# guaranteed byte-identical across hosts. The corpus lands in
# Reference/build/corpus, which is gitignored.
#
# Usage: LIBJXL_DIR=<libjxl checkout> make_corpus.sh
#
# Tests/JXLEncoderTests/CorpusParityTests.swift compares Swift with the pinned
# libjxl over this corpus (see BUILD-libjxl.md, "Local gate run").
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/build/corpus"
TOOL="$HERE/tools/make_corpus.swift"

if [ "$#" -ne 0 ]; then
	echo "usage: make_corpus.sh" >&2
	exit 2
fi
if [ -z "${LIBJXL_DIR:-}" ]; then
	echo "LIBJXL_DIR is not set" >&2
	echo "  Fetch the pinned libjxl with Reference/fetch-libjxl.sh and point LIBJXL_DIR at it" >&2
	exit 1
fi

"$HERE/pin-check.sh" "$LIBJXL_DIR" >/dev/null
TESTDATA="$LIBJXL_DIR/testdata"

rm -rf "$OUT"
mkdir -p "$OUT"

swift "$TOOL" normalize \
	"$HERE/../Tests/JXLEncoderAppleTests/Fixtures/hopper_444.jpg" "$OUT" hopper
swift "$TOOL" normalize \
	"$TESTDATA/external/wesaturate/500px/cvo9xd_keong_macan_srgb8.png" "$OUT" macan
swift "$TOOL" normalize \
	"$TESTDATA/external/wesaturate/500px/tmshre_riaphotographs_srgb8.png" "$OUT" riaphoto
swift "$TOOL" normalize \
	"$TESTDATA/external/wesaturate/500px/u76c0g_bliznaca_srgb8.png" "$OUT" bliznaca
swift "$TOOL" normalize \
	"$TESTDATA/jxl/flower/flower.png" "$OUT" flower
swift "$TOOL" gradient "$OUT"

cp "$TESTDATA/jxl/flower/flower.png.im_q85_420.jpg" "$OUT/recomp_420.jpg"
cp "$TESTDATA/jxl/flower/flower.png.im_q85_444.jpg" "$OUT/recomp_444.jpg"

echo "corpus: $OUT"
