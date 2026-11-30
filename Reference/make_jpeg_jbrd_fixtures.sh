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

# Luma selects DC table 2 and AC table 0, so the DC and AC selectors differ;
# table 2 is a copy of table 0.
segs = segments(source)
dc0 = [seg for seg in segs if seg[0] == 0xC4][0]
selectors = bytearray(source)
sos = segs[-1]
selectors[sos[1] + 6] = 0x20
copy = bytearray(source[dc0[1]:dc0[2]])
copy[4] = 0x02
write("jbrd_selectors.jpg", insert(bytes(selectors), dc0[2], bytes(copy)))

# Both DQT tables in one segment and the first two DHT tables in another, so
# only the last table of each segment ends it.
def merge(data, marker, count):
    found = [seg for seg in segments(data) if seg[0] == marker][:count]
    payload = b"".join(data[s + 4:e] for _, s, e in found)
    merged = b"\xFF" + bytes([marker]) + (len(payload) + 2).to_bytes(2, "big") + payload
    return data[:found[0][1]] + merged + data[found[-1][2]:]

write("jbrd_merged_tables.jpg", merge(merge(source, 0xDB, 2), 0xC4, 2))

# A restart interval of 0 still writes the DRI marker, and so its field.
write("jbrd_dri_zero.jpg", insert(source, after(source, 0xC0), b"\xFF\xDD\x00\x04\x00\x00"))

# The same DQT table defined twice in a row: libjxl binds the first definition.
dqt0 = [seg for seg in segs if seg[0] == 0xDB][0]
write("jbrd_dqt_repeated.jpg", insert(source, dqt0[2], source[dqt0[1]:dqt0[2]]))

# Longer DHT lists and tails reach the wider U32 selectors of num_huff and
# tail_data_len.
dhts = [seg for seg in segs if seg[0] == 0xC4]
block = source[dhts[0][1]:dhts[-1][2]]
for repeats in (3, 7):
    write(f"jbrd_dht_x{repeats}.jpg", insert(source, dhts[-1][2], block * (repeats - 1)))
write("jbrd_tail_300.jpg", source + bytes(range(256)) + bytes(44))
write("jbrd_tail_70000.jpg", source + bytes(i * 7 % 251 for i in range(70000)))

# One-component images with ids other than 1 take the custom component type.
gray = open(f"{core}/hopper_gray_odd.jpg", "rb").read()
gray_segments = segments(gray)
custom_gray = bytearray(gray)
custom_gray[[s for s in gray_segments if s[0] == 0xC0][0][1] + 10] = 7
custom_gray[gray_segments[-1][1] + 5] = 7
write("jbrd_custom_gray_id.jpg", custom_gray)

# 8x16 grayscale: block 0 codes one AC then two ZRLs before EOB, block 1 one ZRL
# before EOB, a restart interval of 1 gives two pad groups, and every pad bit is 0.
def segment(marker, payload):
    return bytes([0xFF, marker]) + (len(payload) + 2).to_bytes(2, "big") + payload

counts = bytes([0, 3] + [0] * 14)
dht_dc = segment(0xC4, bytes([0x00]) + counts + bytes([0, 1, 2]))
dht_ac = segment(0xC4, bytes([0x10]) + counts + bytes([0x00, 0x01, 0xF0]))
# Codes 00, 01, 10 in value order. Block 0: DC cat 1 (01, 1), AC 0x01 (01, 1),
# ZRL (10), ZRL (10), EOB (00), then 0000. Block 1: DC cat 0 (00), ZRL (10),
# EOB (00), then 00.
entropy = bytes([0x6E, 0x80]) + b"\xFF\xD0" + bytes([0x20])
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

# Many blocks ending in ZRL, to reach the wider selectors of the extra-zero-run
# count and block gaps: codes as above, a plain block is DC 00 + EOB 00 and a
# ZRL block is DC 00 + ZRL 10 + EOB 00.
def gray_blocks(blocks, zrl_blocks):
    bits = "".join("001000" if i in zrl_blocks else "0000" for i in range(blocks))
    bits += "1" * (-len(bits) % 8)
    entropy = bytes(int(bits[i:i + 8], 2) for i in range(0, len(bits), 8))
    height = 8 * blocks
    return (
        b"\xFF\xD8"
        + segment(0xDB, bytes([0x00]) + bytes([1] * 64))
        + segment(0xC0, bytes([8, height >> 8, height & 255, 0, 8, 1, 1, 0x11, 0]))
        + dht_dc + dht_ac
        + segment(0xDA, bytes([1, 1, 0x00, 0, 63, 0]))
        + entropy
        + b"\xFF\xD9"
    )

write("jbrd_zrl_gaps.jpg", gray_blocks(100, {0, 4, 25, 76}))
write("jbrd_zrl_many.jpg", gray_blocks(40, set(range(25))))
PY
