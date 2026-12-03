#!/usr/bin/env bash
# Regenerates the gap-measurement corpus (docs/gap-closure-plan.md, Phase A).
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
# Usage: LIBJXL_DIR=<libjxl checkout> make_corpus.sh [--report]
#
# --report, after generating, encodes each PNG with jxlencode at distances 1, 2
# and 3, decodes with $DJXL_REFERENCE (never found on PATH), and prints bytes,
# bits per pixel and mean absolute error (0-255). With $CJXL_REFERENCE set it
# also prints cjxl -e 4 at the same distances (both CLIs need --quiet support,
# libjxl 0.8 or later). The report is a diagnostic: it
# exits 0 whatever the numbers are.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/build/corpus"
TOOL="$HERE/tools/make_corpus.swift"

REPORT=0
case "$#:${1:-}" in
0:) ;;
1:--report) REPORT=1 ;;
*)
	echo "usage: make_corpus.sh [--report]" >&2
	exit 2
	;;
esac

if [ -z "${LIBJXL_DIR:-}" ]; then
	echo "LIBJXL_DIR is not set" >&2
	echo "  Fetch the pinned libjxl with Reference/fetch-libjxl.sh and point LIBJXL_DIR at it" >&2
	exit 1
fi
if [ "$REPORT" = 1 ]; then
	if [ -z "${DJXL_REFERENCE:-}" ]; then
		echo "--report needs DJXL_REFERENCE (path to djxl)" >&2
		exit 1
	fi
	for tool in DJXL_REFERENCE CJXL_REFERENCE; do
		if [ -n "${!tool:-}" ] && [ ! -x "${!tool}" ]; then
			echo "$tool is not an executable: ${!tool}" >&2
			exit 1
		fi
	done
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

[ "$REPORT" = 1 ] || exit 0

swift build -c release --product jxlencode --package-path "$HERE/.." >&2
JXLENCODE="$(swift build -c release --package-path "$HERE/.." --show-bin-path)/jxlencode"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -O "$TOOL" -o "$WORK/make_corpus"

report_line() {
	local encoder="$1" name="$2" distance="$3" jxl="$4"
	local bytes w h mae
	bytes="$(wc -c <"$jxl" | tr -d ' ')"
	if "$DJXL_REFERENCE" "$jxl" "$WORK/decoded.png" --quiet 2>/dev/null &&
		read -r w h mae < <("$WORK/make_corpus" compare "$OUT/$name.png" "$WORK/decoded.png"); then
		awk -v e="$encoder" -v n="$name" -v d="$distance" -v b="$bytes" \
			-v w="$w" -v h="$h" -v m="$mae" \
			'BEGIN { printf "%-9s %-10s d%s  %9d B  %6.3f bpp  MAE %7.3f\n", e, n, d, b, b * 8 / (w * h), m }'
	else
		printf '%-9s %-10s d%s  %9d B  decode or compare failed\n' \
			"$encoder" "$name" "$distance" "$bytes"
	fi
}

for image in "$OUT"/*.png; do
	name="$(basename "$image" .png)"
	for distance in 1 2 3; do
		if "$JXLENCODE" "$image" "$WORK/swift.jxl" "$distance" >/dev/null; then
			report_line swift "$name" "$distance" "$WORK/swift.jxl"
		else
			printf '%-9s %-10s d%s  encode failed\n' swift "$name" "$distance"
		fi
		if [ -n "${CJXL_REFERENCE:-}" ]; then
			if "$CJXL_REFERENCE" "$image" "$WORK/cjxl.jxl" -d "$distance" -e 4 --quiet 2>/dev/null; then
				report_line cjxl-e4 "$name" "$distance" "$WORK/cjxl.jxl"
			else
				printf '%-9s %-10s d%s  encode failed\n' cjxl-e4 "$name" "$distance"
			fi
		fi
	done
done
