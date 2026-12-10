#!/usr/bin/env python3
"""Deterministic seeded DQT table and flat PPM generator for tree_jpeg_* fixtures."""

import argparse
import random
from pathlib import Path


# DQT slots 0, 1, 2 (natural order), found by random search. At the root
# quant-table node the best split's cost plus the split threshold equals the
# unsplit estimate exactly when the four cost lanes are summed
# (l0 + l1) + (l2 + l3), so libjxl keeps a single leaf. Summing
# ((l0 + l2) + l1) + l3, or in one lane, breaks the tie and the learner splits.
NEAR_TIE_TABLES = [
    [
        103, 40, 108, 37, 60, 69, 205, 54,
        110, 96, 20, 166, 123, 120, 217, 76,
        58, 70, 97, 34, 155, 171, 113, 248,
        166, 77, 66, 82, 169, 245, 241, 23,
        56, 217, 220, 162, 31, 119, 92, 181,
        86, 206, 204, 123, 158, 135, 75, 247,
        12, 81, 3, 213, 127, 9, 222, 185,
        5, 249, 127, 38, 237, 232, 120, 205,
    ],
    [
        131, 214, 38, 74, 184, 12, 218, 165,
        72, 22, 153, 60, 151, 165, 75, 38,
        105, 117, 159, 45, 245, 213, 23, 209,
        210, 239, 85, 88, 124, 4, 132, 65,
        136, 144, 160, 141, 96, 72, 89, 255,
        144, 179, 85, 3, 139, 242, 208, 141,
        178, 150, 151, 129, 221, 139, 204, 41,
        169, 225, 207, 31, 121, 245, 195, 228,
    ],
    [
        24, 16, 239, 41, 52, 231, 3, 51,
        27, 210, 189, 109, 6, 147, 183, 130,
        131, 64, 114, 171, 54, 232, 57, 174,
        148, 212, 182, 254, 132, 38, 130, 41,
        62, 96, 30, 213, 118, 140, 73, 73,
        161, 51, 114, 178, 77, 80, 52, 73,
        164, 159, 230, 235, 172, 31, 244, 49,
        252, 81, 23, 163, 40, 47, 125, 237,
    ],
]


def prop0_tables() -> list[list[int]]:
    rng = random.Random(1)
    return [
        [1] * 64,
        [rng.randint(1, 255) for _ in range(64)],
        [1] * 64,
    ]


def prop0_depth2_tables() -> list[list[int]]:
    rng = random.Random(1)
    return [
        [1] * 64,
        [rng.randint(1, 7) for _ in range(64)],
        [rng.randint(1, 255) for _ in range(64)],
    ]


def prop9_tables() -> list[list[int]]:
    rng = random.Random(8)
    return [[rng.randint(1, 255) for _ in range(64)] for _ in range(3)]


def prop15_tables() -> list[list[int]]:
    rng = random.Random(39)
    return [
        [1 if y < 4 else rng.randint(1, 255) for y in range(8) for x in range(8)]
        for _ in range(3)
    ]


def neartie_tables() -> list[list[int]]:
    return [list(table) for table in NEAR_TIE_TABLES]


PRESETS = {
    "prop0": prop0_tables,
    "prop0_depth2": prop0_depth2_tables,
    "prop9": prop9_tables,
    "prop15": prop15_tables,
    "neartie": neartie_tables,
}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--preset", choices=sorted(PRESETS), required=True)
    parser.add_argument("--width", type=int, required=True)
    parser.add_argument("--height", type=int, required=True)
    parser.add_argument("--ppm", type=Path, required=True)
    parser.add_argument("--qtables", type=Path, required=True)
    args = parser.parse_args()

    pixel_count = args.width * args.height
    header = f"P6\n{args.width} {args.height}\n255\n".encode("ascii")
    args.ppm.write_bytes(header + b"\x80\x80\x80" * pixel_count)

    tables = PRESETS[args.preset]()
    args.qtables.write_text(
        "\n".join(" ".join(map(str, table)) for table in tables) + "\n"
    )


if __name__ == "__main__":
    main()
