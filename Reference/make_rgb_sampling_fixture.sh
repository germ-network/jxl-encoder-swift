#!/usr/bin/env bash
# Regenerates rgb_uniform_2x1.jpg: an RGB (Adobe transform 0) JPEG whose three
# components all sample 2x1. JPEGTranscode declines every non-1x1 RGB sampling,
# as cjxl at the pin does (enc_frame.cc:399-405 refuses subsampling without the
# YCbCr transform), so it takes the pixel path. Uniform 2x2 would need 12 blocks
# per MCU, past the 10 an interleaved scan allows.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="$HERE/../Tests/JXLEncoderTests/Fixtures"
APPLE="$HERE/../Tests/JXLEncoderAppleTests/Fixtures"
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
	echo "Error: libjpeg-turbo version mismatch. Pinned: $JPEG_TURBO_VERSION, found: $CJPEG_OUTPUT" >&2
	exit 1
fi

python3 - "$WORK/colors.ppm" <<'PY'
import sys
size = 64
colors = [
    (255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 0),
    (255, 0, 255), (0, 255, 255), (240, 64, 16), (32, 96, 240),
    (255, 96, 0), (64, 0, 255), (0, 160, 64), (192, 0, 96),
    (255, 255, 255), (0, 0, 0), (128, 128, 128), (64, 128, 192),
]
pixels = bytearray()
for y in range(size):
    for x in range(size):
        pixels.extend(colors[(y // 16) * 4 + x // 16])
with open(sys.argv[1], "wb") as output:
    output.write(b"P6\n64 64\n255\n" + pixels)
PY
cjpeg -rgb -quality 90 -sample 2x1,2x1,2x1 -outfile "$CORE/rgb_uniform_2x1.jpg" "$WORK/colors.ppm"
cp "$CORE/rgb_uniform_2x1.jpg" "$APPLE/rgb_uniform_2x1.jpg"
shasum -a 256 "$CORE/rgb_uniform_2x1.jpg"
