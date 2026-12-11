#!/usr/bin/env bash
# Records the length and SHA-256 of the pinned libjxl's e4 output for a fixed
# input set, for LibjxlByteGoldenTests. Pixel cases use `jxl-harness encode`;
# JPEG cases use `encode-jpeg` and record only the codestream its jxlc/jxlp
# boxes carry, since the brob and jbrd boxes are not compared.
#
# `noise WxH` inputs are not committed: each sample is the low byte of a
# xorshift32 (13, 17, 5) stream seeded with 0x9E3779B9 ^ (W << 16) ^ H, in
# row-major RGB order. LibjxlByteGoldenTests.noise builds the same image.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
FIXTURES="$ROOT/Tests/JXLEncoderTests/Fixtures"
OUT="${1:-$FIXTURES/libjxl_e4_byte_goldens.tsv}"
HARNESS="$HERE/build/harness/jxl-harness"
LINKED="$(sed -n 's/^LIBJXL_DIR:[^=]*=//p' "$HERE/build/harness/CMakeCache.txt")"
"$HERE/pin-check.sh" "$LINKED" >/dev/null
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

pixel_cases=(
	'semantic/flower_512.ppm 1'
	'semantic/flower_512.ppm 2.5'
	'semantic/flower_512.ppm 3'
	'semantic/flower_1024.ppm 1'
	'semantic/flower_resampled_d10_48x48.ppm 10'
	'semantic/flower_cfl_dc_d2_48x24.ppm 2'
)
for size in 1x1 7x3 257x1 2049x300; do
	for distance in 1 10; do pixel_cases+=("noise:$size $distance"); done
done
jpeg_cases=(
	semantic/jpeg_flat_444.jpg
	semantic/jpeg_flower_513x267_420.jpg
	semantic/jpeg_flower_513x267_440.jpg
	semantic/jpeg_tiles_736x720_luma_subsampled.jpg
	semantic/distinct_quant_tables.jpg
	hopper_420_odd.jpg
	hopper_420_restart.jpg
	hopper_gray_odd.jpg
	small_422.jpg
	small_440.jpg
	small_444.jpg
)

# Prints "<input_sha256> <length> <sha256>"; with --codestream, of the
# codestream inside a container.
digest() {
	python3 -I - "$@" <<'PYCODE'
import hashlib, sys
args = sys.argv[1:]
codestream = args[0] == '--codestream'
source, output = args[-2:]
data = open(output, 'rb').read()
if codestream:
    pos, code = 0, b''
    while pos < len(data):
        size = int.from_bytes(data[pos:pos + 4], 'big'); kind = data[pos + 4:pos + 8]; header = 8
        if size == 1: size = int.from_bytes(data[pos + 8:pos + 16], 'big'); header = 16
        if size == 0: size = len(data) - pos
        if kind == b'jxlc': code += data[pos + header:pos + size]
        if kind == b'jxlp': code += data[pos + header + 4:pos + size]
        pos += size
    data = code
assert data[:2] == b'\xff\x0a', 'not a bare codestream'
print(hashlib.sha256(open(source, 'rb').read()).hexdigest(), len(data), hashlib.sha256(data).hexdigest())
PYCODE
}

noise() {
	python3 -I - "$1" "$2" <<'PYCODE'
import sys
width, height = map(int, sys.argv[1].split('x'))
state = (0x9E3779B9 ^ (width << 16) ^ height) & 0xFFFFFFFF
samples = bytearray(width * height * 3)
for i in range(len(samples)):
    state ^= (state << 13) & 0xFFFFFFFF
    state ^= state >> 17
    state ^= (state << 5) & 0xFFFFFFFF
    samples[i] = state & 0xFF
open(sys.argv[2], 'wb').write(b'P6\n%d %d\n255\n' % (width, height) + samples)
PYCODE
}

{
	printf '# Pinned libjxl e4 output; written by Reference/make_libjxl_byte_goldens.sh.\n'
	printf '# input is relative to Tests/JXLEncoderTests/Fixtures, or noise:WxH; distance "jpeg" is a JPEG recompression.\n'
	printf '# input\tdistance\tinput_sha256\tlength\tsha256\n'
	for pair in "${pixel_cases[@]}"; do
		read -r input distance <<<"$pair"
		case "$input" in
		noise:*) source="$SCRATCH/${input#noise:}.ppm"; noise "${input#noise:}" "$source" ;;
		*) source="$FIXTURES/$input" ;;
		esac
		"$HARNESS" encode "$source" "$distance" "$SCRATCH/out.jxl"
		read -r input_sha length sha <<<"$(digest "$source" "$SCRATCH/out.jxl")"
		printf '%s\t%s\t%s\t%s\t%s\n' "$input" "$distance" "$input_sha" "$length" "$sha"
	done
	for input in "${jpeg_cases[@]}"; do
		"$HARNESS" encode-jpeg "$FIXTURES/$input" "$SCRATCH/out.jxl"
		read -r input_sha length sha <<<"$(digest --codestream "$FIXTURES/$input" "$SCRATCH/out.jxl")"
		printf '%s\tjpeg\t%s\t%s\t%s\n' "$input" "$input_sha" "$length" "$sha"
	done
} >"$SCRATCH/goldens.tsv"
mv "$SCRATCH/goldens.tsv" "$OUT"
"$HARNESS" version
