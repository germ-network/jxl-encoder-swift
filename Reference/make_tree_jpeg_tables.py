#!/usr/bin/env python3
"""Deterministic seeded DQT table and flat PPM generator for tree_jpeg_* fixtures."""

import argparse
import random
from pathlib import Path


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


PRESETS = {
    "prop0": prop0_tables,
    "prop0_depth2": prop0_depth2_tables,
    "prop9": prop9_tables,
    "prop15": prop15_tables,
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
