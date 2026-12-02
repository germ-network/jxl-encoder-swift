#!/usr/bin/env bash
# Regenerates the ICC family fixtures: real profiles from each admitted family
# embedded in libjpeg-turbo JPEGs, the header prefixes pinned cjxl writes
# for them, and the skcms_Transform goldens for the lookup-table profiles.
#
#   Reference/make_icc_family_fixtures.sh <libjxl-build-dir> <libjxl-testdata-dir> \
#       <harness-build-dir>
#
# <libjxl-build-dir> holds the pinned cjxl and djxl (tools/cjxl, tools/djxl);
# <libjxl-testdata-dir> is the pinned testdata checkout (TESTDATA_COMMIT in
# libjxl.pin), whose Compact-ICC-Profiles are CC0; <harness-build-dir> holds
# jxl-skcms-goldens (Reference/build-harness.sh builds it).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="$HERE/../Tests/JXLEncoderTests/Fixtures"
BUILD="$1"
PROFILES="$2/external/Compact-ICC-Profiles/profiles"
HARNESS="$3"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
JPEG_PREFIX="${JPEG_PREFIX:-/opt/homebrew}"
if [ -d "$JPEG_PREFIX/bin" ]; then
	PATH="$JPEG_PREFIX/bin:$PATH"
fi

# shellcheck source=Reference/libjxl.pin
. "$HERE/libjxl.pin"
CJPEG_OUTPUT="$(cjpeg -version 2>&1 || true)"
if [[ "$CJPEG_OUTPUT" != *"version $JPEG_TURBO_VERSION"* ]]; then
	echo "Error: cjpeg version mismatch. Pinned: $JPEG_TURBO_VERSION, found: $CJPEG_OUTPUT" >&2
	exit 1
fi
DJXL_OUTPUT="$("$BUILD/tools/djxl" --version 2>&1 || true)"
if [[ "$DJXL_OUTPUT" != *"v${LIBJXL_TAG#v}"* ]]; then
	echo "Error: djxl is not the pinned $LIBJXL_TAG: $DJXL_OUTPUT" >&2
	exit 1
fi
CJXL_OUTPUT="$("$BUILD/tools/cjxl" --version 2>&1 || true)"
if [[ "$CJXL_OUTPUT" != *"v${LIBJXL_TAG#v}"* ]]; then
	echo "Error: cjxl is not the pinned $LIBJXL_TAG: $CJXL_OUTPUT" >&2
	exit 1
fi

for name in sRGB-v2-nano Rec2020-g24-v4 sGrey-v4 sGrey-v2-nano CGATS001Compat-v2-micro; do
	cp "$PROFILES/$name.icc" "$HERE/fixtures/$name.icc"
	grep -q "$(shasum -a 256 "$HERE/fixtures/$name.icc" | cut -d' ' -f1)" "$HERE/fixtures/README.md" || {
		echo "Error: $name.icc does not match the SHA-256 in fixtures/README.md" >&2
		exit 1
	}
done

# Synthetic lookup-table profiles, and what pinned skcms_Transform (built
# without floating-point contraction) makes of every LUT profile.
python3 -I "$HERE/make_icc_lut_profiles.py" profiles "$HERE/fixtures"
LUT_PROFILES=(lut-mAB-lab lut-mAB-xyz-noclut lut-mft2-lab lut-mft1-xyz lut-rgb-4in
	lut-2clr lut-gray-lab CGATS001Compat-v2-micro)
PROFILE_FILES=()
for name in "${LUT_PROFILES[@]}" b2a-matrix b2a-malformed; do
	grep -q "$(shasum -a 256 "$HERE/fixtures/$name.icc" | cut -d' ' -f1)" "$HERE/fixtures/README.md" || {
		echo "Error: $name.icc does not match the SHA-256 in fixtures/README.md" >&2
		exit 1
	}
done
for name in "${LUT_PROFILES[@]}"; do PROFILE_FILES+=("$HERE/fixtures/$name.icc"); done
"$HARNESS/jxl-skcms-goldens" "${PROFILE_FILES[@]}" >"$WORK/skcms.json"
python3 -I "$HERE/make_icc_lut_profiles.py" goldens "$HERE/fixtures" "$WORK/skcms.json" \
	"$CORE/icc_skcms_goldens.json" "${LUT_PROFILES[@]}"

# The SDR cicp profile libjxl writes for a colour-encoded image: RGB, v4 para
# TRCs and a cicp tag, no lookup tables.
python3 - "$WORK/c.ppm" <<'PY'
import sys
open(sys.argv[1], "wb").write(b"P6\n8 8\n255\n" + bytes(
    (x * 29 + y * 7 + k * 50) % 256 for y in range(8) for x in range(8) for k in range(3)))
PY
"$BUILD/tools/cjxl" "$WORK/c.ppm" "$WORK/c.jxl" -d 0 -x color_space=RGB_D65_SRG_Rel_SRG --quiet
"$BUILD/tools/djxl" "$WORK/c.jxl" "$WORK/c.png" --icc_out="$HERE/fixtures/libjxl-RGB_D65_SRG_Rel_SRG.icc" --quiet

# A colour and a grey source, cropped from the camera-style fixture.
djpeg -ppm -outfile "$WORK/full.ppm" "$CORE/hopper_420_restart.jpg"
python3 - "$WORK" <<'PY'
import sys
work = sys.argv[1]
data = open(f"{work}/full.ppm", "rb").read()
start = data.index(b"255\n") + 4
pixels, width = data[start:], 200
x0, y0, w, h = 60, 50, 37, 23
out = bytearray()
for y in range(h):
    row = (y0 + y) * width * 3 + x0 * 3
    out += pixels[row:row + w * 3]
open(f"{work}/small.ppm", "wb").write(b"P6\n%d %d\n255\n" % (w, h) + bytes(out))
PY

FX="$HERE/fixtures"
jpeg() { # <name> <profile> [cjpeg flags]
	local name=$1 profile=$2
	shift 2
	cjpeg -quality 90 "$@" -icc "$FX/$profile.icc" -outfile "$CORE/$name.jpg" "$WORK/small.ppm"
}
jpeg icc_srgb_v2_curv sRGB-v2-nano
jpeg icc_rec2020_g24_v4 Rec2020-g24-v4
jpeg icc_cicp_srgb libjxl-RGB_D65_SRG_Rel_SRG
jpeg icc_sgrey_v4_gray sGrey-v4 -grayscale
jpeg icc_sgrey_v2_curv_gray sGrey-v2-nano -grayscale
jpeg icc_sgrey_v4_on_colour sGrey-v4
jpeg icc_srgb_v2_on_gray sRGB-v2-nano -grayscale
jpeg icc_cmyk_lut CGATS001Compat-v2-micro
jpeg icc_lut_mab_lab lut-mAB-lab
jpeg icc_lut_mab_xyz lut-mAB-xyz-noclut
jpeg icc_lut_mft2_lab lut-mft2-lab
jpeg icc_lut_mft1_xyz lut-mft1-xyz
jpeg icc_lut_rgb_4in lut-rgb-4in
jpeg icc_lut_2clr lut-2clr
jpeg icc_lut_gray_lab lut-gray-lab -grayscale
jpeg icc_b2a_matrix b2a-matrix
jpeg icc_b2a_malformed b2a-malformed

# Pinned cjxl rejects a profile whose B2A0 fails skcms's checks.
if "$BUILD/tools/cjxl" "$CORE/icc_b2a_malformed.jpg" "$WORK/malformed.jxl" -e 4 -j 1 --quiet 2>/dev/null; then
	echo "Error: pinned cjxl accepts icc_b2a_malformed.jpg" >&2
	exit 1
fi

# The first 1024 codestream bytes (8192 for the large CMYK profile) cjxl -e 4
# -j 1 writes for each admitted JPEG (cjxl failing here means the profile is
# not admitted). The image header and its coded ICC lie inside them; the tests
# compare only those.
for name in icc_srgb_v2_curv icc_rec2020_g24_v4 icc_cicp_srgb icc_sgrey_v4_gray \
	icc_sgrey_v2_curv_gray icc_sgrey_v4_on_colour icc_srgb_v2_on_gray icc_cmyk_lut \
	icc_lut_mab_lab icc_lut_mab_xyz icc_lut_mft2_lab icc_lut_mft1_xyz icc_lut_rgb_4in \
	icc_lut_2clr icc_lut_gray_lab icc_b2a_matrix; do
	"$BUILD/tools/cjxl" "$CORE/$name.jpg" "$WORK/$name.jxl" -e 4 -j 1 --quiet
	length=1024
	[ "$name" = icc_cmyk_lut ] && length=8192
	python3 -I "$HERE/make_header_goldens.py" --jpeg-prefix "$WORK/$name.jxl" "$CORE/$name.header.bin" "$length"
done
# The ImageIO tests decode the profile-matched fixtures.
APPLE="$HERE/../Tests/JXLEncoderAppleTests/Fixtures"
for name in icc_srgb_v2_curv icc_rec2020_g24_v4 icc_cicp_srgb icc_sgrey_v4_gray icc_sgrey_v2_curv_gray; do
	cp "$CORE/$name.jpg" "$APPLE/"
done
echo "icc family fixtures regenerated"
