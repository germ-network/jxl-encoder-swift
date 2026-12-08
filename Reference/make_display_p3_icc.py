#!/usr/bin/env python3
"""Writes a v4 matrix/TRC Display P3 profile computed from published constants.

Usage: make_display_p3_icc.py <out.icc>

Display P3 is the DCI-P3 primaries with a D65 white and the sRGB transfer
function. The colorants are adapted to the D50 PCS with Bradford, and `chad`
records that adaptation, as ICC v4 requires for a non-D50 source white. Every
value is an s15Fixed16 rounded to nearest, and the header date is fixed, so
the output is byte-for-byte reproducible.
"""
import hashlib
import struct
import sys

PRIMARIES = ((0.680, 0.320), (0.265, 0.690), (0.150, 0.060))
WHITE = (0.3127, 0.3290)
PCS_WHITE = (0.9642, 1.0, 0.8249)
BRADFORD = (
    (0.8951, 0.2664, -0.1614),
    (-0.7502, 1.7135, 0.0367),
    (0.0389, -0.0685, 1.0296),
)
SRGB_CURVE = (2.4, 1 / 1.055, 0.055 / 1.055, 1 / 12.92, 0.04045)
DESCRIPTION = "Display P3"
COPYRIGHT = "Copyright (c) Germ Network."


def mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def apply(m, v):
    return [sum(m[i][k] * v[k] for k in range(3)) for i in range(3)]


def inverse(m):
    (a, b, c), (d, e, f), (g, h, i) = m
    det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    return [
        [(e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det],
        [(f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det],
        [(d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det],
    ]


def xyz(xy):
    x, y = xy
    return [x / y, 1.0, (1 - x - y) / y]


def rgb_to_xyz():
    columns = [xyz(p) for p in PRIMARIES]
    m = [[columns[j][i] for j in range(3)] for i in range(3)]
    scale = apply(inverse(m), xyz(WHITE))
    return [[m[i][j] * scale[j] for j in range(3)] for i in range(3)]


def chromatic_adaptation():
    source = apply(BRADFORD, xyz(WHITE))
    target = apply(BRADFORD, PCS_WHITE)
    gain = [[target[i] / source[i] if i == j else 0.0 for j in range(3)] for i in range(3)]
    return mul(inverse(BRADFORD), mul(gain, BRADFORD))


def s15(values):
    return b"".join(struct.pack(">i", round(v * 65536)) for v in values)


def xyz_tag(values):
    return b"XYZ " + bytes(4) + s15(values)


def mluc(text):
    encoded = text.encode("utf-16-be")
    return (b"mluc" + struct.pack(">III", 0, 1, 12) + b"enUS"
            + struct.pack(">II", len(encoded), 28) + encoded)


def profile():
    chad = chromatic_adaptation()
    colorants = mul(chad, rgb_to_xyz())
    trc = b"para" + bytes(4) + struct.pack(">HH", 3, 0) + s15(SRGB_CURVE)
    tags = [
        (b"desc", mluc(DESCRIPTION)),
        (b"cprt", mluc(COPYRIGHT)),
        (b"wtpt", xyz_tag(PCS_WHITE)),
        (b"rXYZ", xyz_tag([row[0] for row in colorants])),
        (b"gXYZ", xyz_tag([row[1] for row in colorants])),
        (b"bXYZ", xyz_tag([row[2] for row in colorants])),
        (b"rTRC", trc),
        (b"chad", b"sf32" + bytes(4) + s15([v for row in chad for v in row])),
        (b"bTRC", trc),
        (b"gTRC", trc),
    ]

    first = 132 + 12 * len(tags)
    data = bytearray()
    placed = {}
    table = bytearray(struct.pack(">I", len(tags)))
    for signature, body in tags:
        if body not in placed:
            while (first + len(data)) % 4:
                data.append(0)
            placed[body] = first + len(data)
            data += body
        table += signature + struct.pack(">II", placed[body], len(body))
    while (first + len(data)) % 4:
        data.append(0)

    header = bytearray(128)
    struct.pack_into(">I", header, 0, first + len(data))
    header[8:12] = bytes((4, 0x40, 0, 0))
    header[12:24] = b"mntrRGB XYZ "
    struct.pack_into(">6H", header, 24, 2026, 12, 7, 0, 0, 0)
    header[36:40] = b"acsp"
    header[68:80] = s15(PCS_WHITE)
    out = bytearray(header + table + data)
    out[84:100] = hashlib.md5(out).digest()
    return bytes(out)


def main() -> None:
    open(sys.argv[1], "wb").write(profile())


if __name__ == "__main__":
    main()
