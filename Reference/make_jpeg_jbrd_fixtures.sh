#!/usr/bin/env bash
# Regenerates the JPEG fixtures that reach the jbrd Fields branches the rest
# of the corpus lacks: COM, XMP, inter-marker data, tail bytes, zero pad bits
# with ZRL before EOB, custom component ids, nonzero Ah/Al and an empty DHT.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="$HERE/../Tests/JXLEncoderTests/Fixtures"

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

wrjpgcom -comment "jbrd fixture comment" "$CORE/small_444.jpg" >"$CORE/jbrd_com.jpg"

python3 - "$CORE" <<'PY'
import sys

core = sys.argv[1]
source = open(f"{core}/small_444.jpg", "rb").read()

def segments(data):
    """(marker, start, end) for each header segment up to and including SOS."""
    out, pos = [], 2
    while True:
        marker = data[pos + 1]
        end = pos + 2 + ((data[pos + 2] << 8) | data[pos + 3])
        out.append((marker, pos, end))
        if marker == 0xDA:
            return out
        pos = end

def after(data, marker, nth=0):
    return [s for s in segments(data) if s[0] == marker][nth][2]

def insert(data, at, payload):
    return data[:at] + payload + data[at:]

def write(name, data):
    open(f"{core}/{name}", "wb").write(bytes(data))

xmp_tag = b"http://ns.adobe.com/xap/1.0/\x00"
xmp_body = xmp_tag + b"<x:xmpmeta xmlns:x='adobe:ns:meta/'/>"
write("jbrd_xmp.jpg", insert(source, after(source, 0xE0),
      b"\xFF\xE1" + (len(xmp_body) + 2).to_bytes(2, "big") + xmp_body))

# Fill and garbage between two header segments, never inside a scan.
fill = insert(source, after(source, 0xC0), b"\x00\xAA\x55")
fill = insert(fill, after(source, 0xE0), b"\xFF\xFF")
write("jbrd_fill.jpg", fill)

write("jbrd_tail.jpg", source + b"\xDE\xAD\xBE\xEF\x00")

# Component ids other than 1,2,3 or R,G,B read as YCbCr in both readers.
custom = bytearray(source)
for marker, start, end in segments(source):
    if marker == 0xC0:
        for c in range(3):
            custom[start + 4 + 6 + 3 * c] = 4 + c
    if marker == 0xDA:
        for c in range(3):
            custom[start + 5 + 2 * c] = 4 + c
write("jbrd_custom_ids.jpg", custom)

# A sequential scan ignores Ah/Al, so libjxl keeps the bytes for the decoder.
# libjpeg-turbo refuses the file, so only the JPEG XL readers can use it.
ah_al = bytearray(source)
sos = segments(source)[-1]
ah_al[sos[2] - 1] = 0x12
write("jbrd_ah_al.jpg", ah_al)

write("jbrd_empty_dht.jpg", insert(source, after(source, 0xC0), b"\xFF\xC4\x00\x02"))

# 8x16 grayscale: block 0 codes one AC then two ZRLs before EOB, block 1 is
# empty, a restart interval of 1 gives two pad groups, and every pad bit is 0.
def segment(marker, payload):
    return bytes([0xFF, marker]) + (len(payload) + 2).to_bytes(2, "big") + payload

counts = bytes([0, 3] + [0] * 14)
dht_dc = segment(0xC4, bytes([0x00]) + counts + bytes([0, 1, 2]))
dht_ac = segment(0xC4, bytes([0x10]) + counts + bytes([0x00, 0x01, 0xF0]))
# Codes 00, 01, 10 in value order. Block 0: DC cat 1 (01, 1), AC 0x01 (01, 1),
# ZRL (10), ZRL (10), EOB (00), then 0000. Block 1: DC cat 0 (00), EOB (00).
entropy = bytes([0x6E, 0x80]) + b"\xFF\xD0" + bytes([0x00])
tiny = (
    b"\xFF\xD8"
    + segment(0xDB, bytes([0x00]) + bytes([1] * 64))
    + segment(0xC0, bytes([8, 0, 16, 0, 8, 1, 1, 0x11, 0]))
    + dht_dc + dht_ac
    + segment(0xDD, bytes([0, 1]))
    + segment(0xDA, bytes([1, 1, 0x00, 0, 63, 0]))
    + entropy
    + b"\xFF\xD9"
)
write("jbrd_zero_pad_zrl.jpg", tiny)
PY
