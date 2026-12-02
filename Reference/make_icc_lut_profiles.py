#!/usr/bin/env python3
"""Synthetic lookup-table ICC profiles and the skcms goldens that go with them.

  make_icc_lut_profiles.py profiles <fixtures-dir>
      writes the synthetic profiles as <fixtures-dir>/<name>.icc
  make_icc_lut_profiles.py goldens <fixtures-dir> <harness-output.json> <out.json> <name>...
      merges the jxl-skcms-goldens output, which lists the named profiles in
      order, with each profile's bytes

Every profile is built from fixed formulas, so the output is deterministic.
Colour content follows a gamma-2.2 sRGB model through the profile's own
encoding so that unit inputs map to plausible, distinct primaries.
"""
import base64
import json
import struct
import sys

D50 = (0.9642, 1.0, 0.8249)
SRGB_D50 = ((0.4360, 0.3851, 0.1431), (0.2225, 0.7169, 0.0606), (0.0139, 0.0971, 0.7141))


def be16(v):
    return struct.pack(">H", v)


def be32(v):
    return struct.pack(">I", v)


def s15(v):
    return struct.pack(">i", round(v * 65536))


def sig(text):
    return text.encode("ascii")


def pad4(data):
    return data + b"\0" * (-len(data) % 4)


def xyz_tag(x, y, z):
    return sig("XYZ ") + b"\0" * 4 + s15(x) + s15(y) + s15(z)


def curv(entries):
    return sig("curv") + b"\0" * 4 + be32(len(entries)) + b"".join(be16(e) for e in entries)


def para(kind, *params):
    return sig("para") + b"\0" * 4 + be16(kind) + b"\0" * 2 + b"".join(s15(p) for p in params)


def gamma(g):
    return curv([round(g * 256)])


def clamp(v, low=0.0, high=1.0):
    return max(low, min(high, v))


def srgb_xyz(r, g, b):
    lin = [clamp(c) ** 2.2 for c in (r, g, b)]
    return [sum(SRGB_D50[row][col] * lin[col] for col in range(3)) for row in range(3)]


def lab_normalised(xyz):
    def f(t):
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116

    fx, fy, fz = (f(xyz[i] / D50[i]) for i in range(3))
    lightness, a, b = 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)
    return [clamp(lightness / 100), clamp((a + 128) / 255), clamp((b + 128) / 255)]


def sample(value, width):
    scale = 255 if width == 1 else 65535
    return bytes([round(value * scale)]) if width == 1 else be16(round(value * scale))


def grid_bytes(points, width, colour):
    """CLUT samples, the first input varying slowest."""
    out = b""

    def walk(prefix):
        nonlocal out
        if len(prefix) == len(points):
            out += b"".join(sample(v, width) for v in colour(*prefix))
            return
        axis = len(prefix)
        for i in range(points[axis]):
            walk(prefix + [i / (points[axis] - 1)])

    walk([])
    return out


def mft(wide, inputs, grid, input_tables, colour, output_tables):
    entries_in, entries_out = len(input_tables[0]), len(output_tables[0])
    width = 2 if wide else 1
    head = sig("mft2" if wide else "mft1") + b"\0" * 4 + bytes([inputs, 3, grid, 0])
    head += b"".join(s15(v) for v in (1, 0, 0, 0, 1, 0, 0, 0, 1))
    if wide:
        head += be16(entries_in) + be16(entries_out)
    body = b"".join(sample(v, width) for table in input_tables for v in table)
    body += grid_bytes([grid] * inputs, width, colour)
    body += b"".join(sample(v, width) for table in output_tables for v in table)
    return head + body


def table(entries, shape):
    return [shape(i / (entries - 1)) for i in range(entries)]


def mab(inputs, b_curves, m_curves=None, matrix=None, a_curves=None, clut=None, type_="mAB "):
    """`clut` is (points, width, colour). Sections follow the 32-byte header."""
    body, offsets = b"", [0] * 5

    def place(slot, data):
        nonlocal body
        offsets[slot] = 32 + len(body)
        body += pad4(data)

    place(0, b"".join(pad4(c) for c in b_curves))
    if matrix is not None:
        place(1, b"".join(s15(v) for v in matrix))
    if m_curves is not None:
        place(2, b"".join(pad4(c) for c in m_curves))
    if a_curves is not None:
        place(4, b"".join(pad4(c) for c in a_curves))
    if clut is not None:
        points, width, colour = clut
        data = bytes(points) + b"\0" * (16 - len(points)) + bytes([width, 0, 0, 0])
        place(3, data + grid_bytes(points, width, colour))
    head = sig(type_) + b"\0" * 4 + bytes([inputs, 3, 0, 0]) + b"".join(be32(o) for o in offsets)
    return head + body


def profile(data_space, pcs, a2b, version=0x04300000, device_class="mntr", extra=()):
    tags = [("wtpt", xyz_tag(*D50)), *([("A2B0", a2b)] if a2b else []), *extra]
    count = len(tags)
    offset = 132 + 12 * count
    table_bytes, blocks = be32(count), b""
    for name, data in tags:
        table_bytes += sig(name) + be32(offset + len(blocks)) + be32(len(data))
        blocks += pad4(data)
    header = be32(0) + b"\0" * 4 + be32(version) + sig(device_class) + sig(data_space) + sig(pcs)
    header += struct.pack(">6H", 2026, 12, 1, 0, 0, 0) + sig("acsp") + b"\0" * 28
    header += s15(D50[0]) + s15(D50[1]) + s15(D50[2])
    header += b"\0" * (128 - len(header))
    data = header + table_bytes + blocks
    return be32(len(data)) + data[4:]


def matrix_profile(b2a):
    """An sRGB-like matrix/TRC profile whose only lookup table is a B2A0."""
    curve = para(3, 2.4, 0.9479, 0.0521, 0.0774, 0.0405)
    colorants = [
        (name, xyz_tag(*(SRGB_D50[row][column] for row in range(3))))
        for column, name in enumerate(("rXYZ", "gXYZ", "bXYZ"))
    ]
    return profile(
        "RGB ", "XYZ ", None, extra=[*colorants, *((t, curve) for t in ("rTRC", "gTRC", "bTRC")), ("B2A0", b2a)]
    )


def lab_colour(r, g, b):
    return lab_normalised(srgb_xyz(r, g, b))


def build():
    profiles = {}

    # RGB data, Lab PCS: A curves (one that leaves 0...1 at both ends, so the
    # clamp before the CLUT matters), a 16-bit CLUT with unequal axes, M
    # curves, matrix, B curves.
    profiles["lut-mAB-lab"] = profile(
        "RGB ",
        "Lab ",
        mab(
            3,
            b_curves=[curv([0, 0x4000, 0xB000, 0xFFFF]), para(1, 0.9, 1, 0), gamma(0.9)],
            m_curves=[para(0, 1.1), curv([0, 0x7000, 0xFFFF]), para(3, 2.4, 0.9479, 0.0521, 0.0774, 0.0405)],
            matrix=[0.9, 0.05, 0, 0, 0.95, 0.03, 0.02, 0, 0.97, 0.02, 0.01, 0],
            a_curves=[
                para(4, 1.2, 0.9, 0.05, 0.1, 0.04, 0.1, -0.03),
                curv([0, 0x3000, 0x9000, 0xD000, 0xFFFF]),
                curv([]),
            ],
            clut=([5, 4, 3], 2, lab_colour),
        ),
    )

    # XYZ PCS with no CLUT: M curves, matrix and B curves only. The matrix is
    # pre-scaled by 32768/65535 because skcms scales an mAB matrix by the
    # inverse for an XYZ connection space.
    scale = 32768 / 65535
    profiles["lut-mAB-xyz-noclut"] = profile(
        "RGB ",
        "XYZ ",
        mab(
            3,
            b_curves=[curv([0, 0xFFFF]), curv([]), para(0, 1.0)],
            m_curves=[para(3, 2.4, 0.9479, 0.0521, 0.0774, 0.0405)] * 3,
            matrix=[v * scale for row in SRGB_D50 for v in row] + [0, 0, 0],
        ),
    )

    # Legacy 16-bit table with Lab PCS; one output table is the identity line.
    profiles["lut-mft2-lab"] = profile(
        "RGB ",
        "Lab ",
        mft(
            True,
            3,
            5,
            [table(7, lambda x, g=g: x ** (1 / g)) for g in (1.8, 2.2, 2.6)],
            lab_colour,
            [table(5, lambda x: x), table(5, lambda x: x ** 0.9), table(5, lambda x: x ** 1.1)],
        ),
        version=0x02400000,
    )

    # Legacy 8-bit table with XYZ PCS: catches an mAB scale applied to an mft.
    profiles["lut-mft1-xyz"] = profile(
        "RGB ",
        "XYZ ",
        mft(
            False,
            3,
            4,
            [table(256, lambda x: x), table(256, lambda x: x ** 0.9), table(256, lambda x: x)],
            lambda r, g, b: [clamp(v) for v in srgb_xyz(r, g, b)],
            [table(256, lambda x: x)] * 3,
        ),
        version=0x02400000,
    )

    # RGB data with a fourth CLUT input, which skcms sets to 1. An 8-bit CLUT.
    def four_input(r, g, b, k):
        return lab_normalised([v * (0.5 + 0.5 * k) for v in srgb_xyz(r, g, b)])

    profiles["lut-rgb-4in"] = profile(
        "RGB ",
        "Lab ",
        mab(
            4,
            b_curves=[curv([]), curv([0, 0x8000, 0xFFFF]), curv([])],
            a_curves=[curv([]), curv([]), curv([0, 0x6000, 0xFFFF]), curv([])],
            clut=([3, 3, 3, 2], 1, four_input),
        ),
    )

    # An Unknown data space with two inputs.
    def two_colour(u, v):
        x, y, z = (
            SRGB_D50[row][0] * u ** 2.2 + SRGB_D50[row][1] * v ** 2.2 + 0.5 * SRGB_D50[row][2]
            for row in range(3)
        )
        return lab_normalised([x, y, z])

    profiles["lut-2clr"] = profile(
        "2CLR",
        "Lab ",
        mab(
            2,
            b_curves=[curv([]), curv([]), curv([])],
            a_curves=[curv([0, 0x5000, 0xFFFF]), para(0, 1.5)],
            clut=([4, 5], 2, two_colour),
        ),
    )

    # Gray with an A2B and no kTRC.
    profiles["lut-gray-lab"] = profile(
        "GRAY",
        "Lab ",
        mab(
            1,
            b_curves=[curv([]), curv([]), curv([])],
            a_curves=[para(3, 2.2, 1, 0, 0.0, 0.0)],
            clut=([9], 2, lambda v: [clamp(v ** 0.9), 128 / 255, 128 / 255]),
        ),
    )

    # A matrix/TRC profile with a valid B2A0 and no A2B, and one whose B2A0
    # fails skcms's grid check (one grid point), which fails the whole parse.
    xyz_to_rgb = mft(
        True,
        3,
        3,
        [table(5, lambda x: x ** 0.9)] * 3,
        lambda x, y, z: [x, y, z],
        [table(5, lambda x: x ** 1.1)] * 3,
    )
    profiles["b2a-matrix"] = matrix_profile(xyz_to_rgb)
    profiles["b2a-malformed"] = matrix_profile(xyz_to_rgb[:10] + b"\x01" + xyz_to_rgb[11:])
    return profiles


def custom_matrix_profile(wp_xy, primaries_xy, trc):
    """Matrix/TRC profile with an identity chad whose colorants and wtpt are the given xy; SetFieldsFromICC reads back xy within s15.16 quantization."""
    wx, wy = wp_xy
    wtpt = xyz_tag(wx / wy, 1.0, (1.0 - wx - wy) / wy)
    chad = sig("sf32") + b"\0" * 4 + b"".join(s15(v) for v in (1, 0, 0, 0, 1, 0, 0, 0, 1))
    cols = [xyz_tag(px, py, 1.0 - px - py) for (px, py) in primaries_xy]
    tags = [
        ("wtpt", wtpt),
        ("chad", chad),
        ("rXYZ", cols[0]),
        ("gXYZ", cols[1]),
        ("bXYZ", cols[2]),
        ("rTRC", trc),
        ("gTRC", trc),
        ("bTRC", trc),
    ]
    count = len(tags)
    offset = 132 + 12 * count
    table_bytes, blocks = be32(count), b""
    for name, data in tags:
        table_bytes += sig(name) + be32(offset + len(blocks)) + be32(len(data))
        blocks += pad4(data)
    header = be32(0) + b"\0" * 4 + be32(0x02400000) + sig("mntr") + sig("RGB ") + sig("XYZ ")
    header += struct.pack(">6H", 2026, 12, 1, 0, 0, 0) + sig("acsp") + b"\0" * 28
    header += s15(D50[0]) + s15(D50[1]) + s15(D50[2])
    header += b"\0" * (128 - len(header))
    data = header + table_bytes + blocks
    return be32(len(data)) + data[4:]


def custom_detect_profiles():
    g22 = para(0, 2.2)
    return {
        "custom-adobe98": custom_matrix_profile(
            (0.3127, 0.3290), [(0.64, 0.33), (0.21, 0.71), (0.15, 0.06)], para(0, 563 / 256)
        ),
        "custom-prophoto": custom_matrix_profile(
            (0.345700, 0.358500), [(0.734699, 0.265301), (0.159597, 0.840403), (0.036598, 0.000105)], para(0, 1.8)
        ),
        "custom-matvec-tie": custom_matrix_profile(
            (0.420424, 0.440421), [(0.603006, 0.29362), (0.27676, 0.763462), (0.193012, 0.062264)], g22
        ),
        "custom-adapt-tie": custom_matrix_profile(
            (0.410957, 0.362571), [(0.677932, 0.294412), (0.326539, 0.780907), (0.166768, 0.032407)], g22
        ),
        "custom-matmul-tie": custom_matrix_profile(
            (0.3437, 0.349013), [(0.681348, 0.335629), (0.254188, 0.664044), (0.159175, 0.031774)], g22
        ),
        "custom-inv-tie": custom_matrix_profile(
            (0.432125, 0.436565), [(0.719936, 0.309261), (0.302736, 0.750259), (0.178563, 0.049845)], g22
        ),
        "custom-wx-over1": custom_matrix_profile(
            (1.05, 0.33), [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)], g22
        ),
    }


def strip_cicp_and_optionally_scale(data, scale_xyz=False):
    count = struct.unpack(">I", data[128:132])[0]
    tags = []
    for i in range(count):
        off = 132 + 12 * i
        sig_name = data[off : off + 4].decode("ascii")
        toff, tsize = struct.unpack(">II", data[off + 4 : off + 12])
        if sig_name == "cicp":
            continue
        tags.append((sig_name, toff, tsize))
    blocks = b""
    unique_map = {}
    new_tags = []
    new_count = len(tags)
    base_off = 132 + 12 * new_count
    for sig_name, toff, tsize in tags:
        key = (toff, tsize)
        if key not in unique_map:
            payload = bytearray(data[toff : toff + tsize])
            if scale_xyz and sig_name in ("rXYZ", "gXYZ", "bXYZ"):
                for k in range(3):
                    val = struct.unpack(">i", payload[8 + 4 * k : 12 + 4 * k])[0]
                    scaled = round(val * 10000 / 203)
                    payload[8 + 4 * k : 12 + 4 * k] = struct.pack(">i", scaled)
            unique_map[key] = (base_off + len(blocks), tsize)
            blocks += pad4(bytes(payload))
        new_off, new_size = unique_map[key]
        new_tags.append((sig_name, new_off, new_size))
    table_bytes = be32(new_count)
    for sig_name, noff, nsize in new_tags:
        table_bytes += sig(sig_name) + be32(noff) + be32(nsize)
    out = bytearray(data[:128]) + table_bytes + blocks
    out[0:4] = be32(len(out))
    return bytes(out)


def perturb_trc_entry(data, index=40, delta=2000):
    buf = bytearray(data)
    count = struct.unpack(">I", buf[128:132])[0]
    for i in range(count):
        off = 132 + 12 * i
        if buf[off : off + 4] == b"rTRC":
            toff, _ = struct.unpack(">II", buf[off + 4 : off + 12])
            assert buf[toff : toff + 4] == b"curv", "expected curv rTRC"
            n = struct.unpack(">I", buf[toff + 8 : toff + 12])[0]
            assert index < n, "TRC index out of range"
            val = struct.unpack(">H", buf[toff + 12 + 2 * index : toff + 14 + 2 * index])[0]
            buf[toff + 12 + 2 * index : toff + 14 + 2 * index] = be16(min(65535, val + delta))
            return bytes(buf)
    raise AssertionError("rTRC tag not found")


def main():
    mode = sys.argv[1]
    if mode == "profiles":
        directory = sys.argv[2]
        for name, data in build().items():
            open(f"{directory}/{name}.icc", "wb").write(data)
    elif mode == "pq-variants":
        directory = sys.argv[2]
        rec2020_pq = open(f"{directory}/Rec2020_PQ_cicp.icc", "rb").read()
        open(f"{directory}/pq-rec2020-nocicp-unscaled.icc", "wb").write(
            strip_cicp_and_optionally_scale(rec2020_pq, scale_xyz=False)
        )
        open(f"{directory}/pq-rec2020-nocicp-scaled.icc", "wb").write(
            strip_cicp_and_optionally_scale(rec2020_pq, scale_xyz=True)
        )
        e_pq = open(f"{directory}/pq-rgb-e-srgb.icc", "rb").read()
        open(f"{directory}/pq-rgb-e-srgb-perturbed.icc", "wb").write(perturb_trc_entry(e_pq))
    elif mode == "detect-custom":
        directory = sys.argv[2]
        for name, data in custom_detect_profiles().items():
            open(f"{directory}/{name}.icc", "wb").write(data)
    elif mode == "goldens":
        directory = sys.argv[2]
        result = json.load(open(sys.argv[3]))
        out = {"inputs": result["inputs"], "profiles": []}
        names = sys.argv[5:]
        assert len(names) == len(result["profiles"]), "profile count differs from the harness's"
        for name, outputs in zip(names, result["profiles"]):
            icc = open(f"{directory}/{name}.icc", "rb").read()
            out["profiles"].append(
                {"name": name, "profile": base64.b64encode(icc).decode("ascii"), "outputs": outputs}
            )
        with open(sys.argv[4], "w") as f:
            f.write('{"inputs":' + json.dumps(out["inputs"], separators=(",", ":")) + ',"profiles":[\n')
            f.write(",\n".join(json.dumps(p, separators=(",", ":")) for p in out["profiles"]))
            f.write("\n]}\n")
    elif mode == "detect-goldens":
        out_path = sys.argv[2]
        specs = sys.argv[3:]
        entries = []
        for spec in specs:
            name, jpeg_name, icc_path, detect_path, expected_tf = spec.split(":")
            icc_bytes = open(icc_path, "rb").read()
            detected = json.load(open(detect_path))
            if expected_tf != "-":
                assert not detected["gamma_from_table_fit"], f"{name}: verdict relied on a table gamma fit"
                assert detected["transfer_function_name"] == expected_tf, (
                    f"{name}: expected verdict {expected_tf}, got {detected['transfer_function_name']}"
                )
                diffs = [
                    (c["tf"] + ("(pre)" if c["precheck"] else ""), c["matched"], c["max_byte_diff"])
                    for c in detected["candidates"]
                ]
                matched = [d for d in diffs if d[1]]
                nearest = min(diffs, key=lambda d: d[2]) if diffs else None
                summary = matched[0] if matched else nearest
                print(
                    f"verdict {name}: tf={detected['transfer_function_name']} ({detected['transfer_function']}), "
                    f"max_byte_diff={summary[2] if summary else -1} (candidate={summary[0] if summary else 'none'})"
                )
            entry = {"name": name, "jpeg": None if jpeg_name == "-" else jpeg_name, "profile": base64.b64encode(icc_bytes).decode("ascii")}
            entry.update(detected)
            entries.append(entry)
        with open(out_path, "w") as f:
            f.write('{"profiles":[\n')
            f.write(",\n".join(json.dumps(e, separators=(",", ":")) for e in entries))
            f.write("\n]}\n")
    elif mode == "rgb888-goldens":
        harness_json, out_path = sys.argv[2], sys.argv[3]
        result = json.load(open(harness_json))
        specs = sys.argv[4:]
        assert len(specs) == len(result["profiles"]), "profile count differs from the harness's"
        profiles = []
        for spec, outputs in zip(specs, result["profiles"]):
            name, icc_path = spec.split(":")
            icc_bytes = open(icc_path, "rb").read()
            profiles.append(
                {"name": name, "profile": base64.b64encode(icc_bytes).decode("ascii"), "outputs": outputs}
            )
        with open(out_path, "w") as f:
            f.write('{"inputs":' + json.dumps(result["inputs"], separators=(",", ":")) + ',"profiles":[\n')
            f.write(",\n".join(json.dumps(p, separators=(",", ":")) for p in profiles))
            f.write("\n]}\n")
    else:
        raise SystemExit(__doc__)


main()
