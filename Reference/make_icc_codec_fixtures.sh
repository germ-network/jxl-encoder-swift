#!/usr/bin/env bash
# Regenerates Tests/JXLEncoderTests/Fixtures/icc_codec: profiles that reach the
# ICCCodec paths the JPEG corpus does not (lumi, bkpt and kXYZ tags, the MSFT,
# SGI and SUNW platform predictions, a 3-in/4-out mBA CLUT), each with the
# pinned libjxl PredictICC output beside it. Needs Reference/build-harness.sh.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/../Tests/JXLEncoderTests/Fixtures/icc_codec"
JXL_SOURCE="${JXL_SOURCE:-${LIBJXL_DIR:-$HOME/tmp/automation/libjxl-v0.12.0}}"
BUILD="$HERE/build/harness"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# shellcheck source=Reference/libjxl.pin
. "$HERE/libjxl.pin"
[[ "$(git -C "$JXL_SOURCE" rev-parse HEAD)" == "$LIBJXL_COMMIT" ]]
[[ -r "$BUILD/libjxl/lib/libjxl-internal.a" ]]

mkdir -p "$OUT"
python3 - "$OUT" <<'PY'
import struct, sys

out = sys.argv[1]

def s15(v):
    return struct.pack(">i", round(v * 65536))

def xyz(x, y, z):
    return b"XYZ \0\0\0\0" + s15(x) + s15(y) + s15(z)

def curv_identity():
    return b"curv\0\0\0\0" + struct.pack(">I", 0)

def mba():
    # B curves (3), no matrix or M curves, a 2x2x2 8-bit CLUT, A curves (4).
    b_curves = curv_identity() * 3
    clut = bytes([2, 2, 2] + [0] * 13) + bytes([1, 0, 0, 0])
    clut += bytes((i * 37 + 11) % 256 for i in range(8 * 4))
    clut += bytes(-len(clut) % 4)
    a_curves = curv_identity() * 4
    b_off = 32
    clut_off = b_off + len(b_curves)
    a_off = clut_off + len(clut)
    head = b"mBA \0\0\0\0" + bytes([3, 4, 0, 0])
    head += struct.pack(">IIIII", b_off, 0, 0, clut_off, a_off)
    return head + b_curves + clut + a_curves

def profile(platform):
    # bkpt, lumi and kXYZ each follow a tag that is not 20 bytes (or none),
    # so only their own 20-byte prediction (enc_icc_codec.cc:225-229) saves
    # the explicit size.
    tags = [
        (b"bkpt", xyz(0.0, 0.0, 0.0)),
        (b"wtpt", xyz(0.9642, 1.0, 0.8249)),
        (b"B2A0", mba()),
        (b"lumi", xyz(0.0, 80.0, 0.0)),
        (b"cprt", b"text\0\0\0\0No copyright, test data\0"),
        (b"kXYZ", xyz(0.9642, 1.0, 0.8249)),
        (b"rXYZ", xyz(0.4361, 0.2225, 0.0139)),
        (b"gXYZ", xyz(0.3851, 0.7169, 0.0971)),
        (b"bXYZ", xyz(0.1431, 0.0606, 0.7141)),
    ]
    offset = 128 + 4 + 12 * len(tags)
    table, data = b"", b""
    for signature, body in tags:
        table += signature + struct.pack(">II", offset + len(data), len(body))
        data += body + bytes(-len(body) % 4)
    size = offset + len(data)
    header = struct.pack(">I", size) + b"\0\0\0\0" + bytes([4, 0x40, 0, 0])
    header += b"mntrRGB XYZ " + bytes(12) + b"acsp" + platform
    header += bytes(24) + struct.pack(">I", 0)
    header += s15(0.9642) + s15(1.0) + s15(0.8249)
    header += bytes(128 - len(header))
    return header + struct.pack(">I", len(tags)) + table + data

for name, platform in [("msft", b"MSFT"), ("sgi", b"SGI "), ("sunw", b"SUNW")]:
    with open(f"{out}/{name}.icc", "wb") as f:
        f.write(profile(platform))
PY

c++ -std=c++17 -O1 -I"$JXL_SOURCE" -I"$BUILD/libjxl/lib/include" \
	-I"$JXL_SOURCE/lib/include" -I"$JXL_SOURCE/third_party/highway" \
	"$HERE/tools/icc_predict.cc" "$BUILD/libjxl/lib/libjxl-internal.a" \
	$(find "$BUILD" -name 'libhwy.a' -o -name 'libbrotlienc*.a' -o -name 'libbrotlidec*.a' -o -name 'libbrotlicommon*.a' | sort) \
	-o "$WORK/icc_predict"
for name in msft sgi sunw; do
	"$WORK/icc_predict" "$OUT/$name.icc" "$OUT/$name.predicted"
done
shasum -a 256 "$OUT"/*
