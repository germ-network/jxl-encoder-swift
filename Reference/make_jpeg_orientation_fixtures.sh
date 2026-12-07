#!/usr/bin/env bash
# Regenerates the orientation-6 JPEG fixture (small_444.jpg with a big-endian
# Exif APP1 segment spliced straight after SOI) and the codestream header prefix
# that pinned cjxl -e 4 -j 1 writes for it.
#
#   Reference/make_jpeg_orientation_fixtures.sh [cjxl-binary]
#
# Defaults to the cjxl Reference/build-harness.sh builds.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="$HERE/../Tests/JXLEncoderTests/Fixtures"
CJXL="${1:-$HERE/build/harness/libjxl/tools/cjxl}"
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
CJXL_OUTPUT="$("$CJXL" --version 2>&1 || true)"
if [[ "$CJXL_OUTPUT" != *"v${LIBJXL_TAG#v}"* ]]; then
	echo "Error: cjxl is not the pinned $LIBJXL_TAG: $CJXL_OUTPUT" >&2
	exit 1
fi

python3 -I - "$CORE" <<'PY'
import sys

core = sys.argv[1]
source = open(f"{core}/small_444.jpg", "rb").read()
assert source[:2] == b"\xFF\xD8"

# Big-endian TIFF IFD0 with one SHORT count-1 orientation=6 entry, matching
# PortableJPEGRecompressionTests.exifSegment(orientation: 6, littleEndian: false).
tiff = (
    b"MM\x00\x2A"
    + (8).to_bytes(4, "big")
    + (1).to_bytes(2, "big")
    + (0x0112).to_bytes(2, "big")
    + (3).to_bytes(2, "big")
    + (1).to_bytes(4, "big")
    + (6).to_bytes(2, "big")
    + b"\x00\x00"
    + (0).to_bytes(4, "big")
)
payload = b"Exif\x00\x00" + tiff
app1 = b"\xFF\xE1" + (len(payload) + 2).to_bytes(2, "big") + payload
open(f"{core}/orientation_6.jpg", "wb").write(source[:2] + app1 + source[2:])
PY

"$CJXL" "$CORE/orientation_6.jpg" "$WORK/orientation_6.jxl" -e 4 -j 1 --quiet
python3 -I "$HERE/make_header_goldens.py" --jpeg-prefix \
	"$WORK/orientation_6.jxl" "$CORE/orientation_6.header.bin"
