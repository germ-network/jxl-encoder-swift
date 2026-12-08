#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="${1:-$ROOT/Tests/JXLEncoderTests/Fixtures/semantic}"
HARNESS="${HARNESS:-$HERE/build/harness/jxl-harness}"
LINKED="$(sed -n 's/^LIBJXL_DIR:[^=]*=//p' "$HERE/build/harness/CMakeCache.txt")"
"$HERE/pin-check.sh" "$LINKED"
mkdir -p "$OUT"
if [[ "$ROOT/Tests/JXLEncoderTests/Fixtures/semantic/flower_1024.ppm" != "$OUT/flower_1024.ppm" ]]; then
  cp "$ROOT/Tests/JXLEncoderTests/Fixtures/semantic/flower_1024.ppm" "$OUT/flower_1024.ppm"
fi
python3 "$HERE/make_pixel_lifecycle_input.py" "$OUT/pixel_lifecycle_2057x521.ppm"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT
"$HARNESS" quantized-ac "$SCRATCH/bounded_quantized.sem"
"$HARNESS" quantized-edge-ac "$ROOT/Tests/JXLEncoderTests/Fixtures/edge_dct.dump" "$SCRATCH/edge_fixed_quantized.sem"
"$HARNESS" e4-quantized-ac "$SCRATCH/e4_bounded_quantized.sem"
"$HARNESS" e4-quantized-edge-ac "$ROOT/Tests/JXLEncoderTests/Fixtures/edge_dct.dump" "$SCRATCH/e4_edge_quantized.sem"
python3 - "$SCRATCH/e4_policy.ppm" <<'PYCODE'
from pathlib import Path
import sys
Path(sys.argv[1]).write_bytes(b"P6\n8 80\n255\n" + bytes([0, 0, 0]) * 8 * 80)
PYCODE
"$HARNESS" encode "$SCRATCH/e4_policy.ppm" 1 "$SCRATCH/e4_policy.jxl"
"$HARNESS" e4-caller-witness "$SCRATCH/e4_policy.jxl" \
  "$SCRATCH/e4_caller_witness.sem" "$SCRATCH/e4_caller_witness.dump"
"$HARNESS" coded-dimensions "$SCRATCH/coded_dimensions.sem"
"$HARNESS" quant-bias "$SCRATCH/quant_bias.sem"
"$HARNESS" srgb-transfer "$SCRATCH/srgb_transfer.sem"
"$HARNESS" distance-params "$SCRATCH/distance_params.sem"
python3 "$HERE/make_distance_filter_fixture.py" "$HARNESS" "$SCRATCH/distance_params.sem" "$SCRATCH/distance_filters.sem"
python3 "$HERE/make_dc_boundary_fixture.py" "$HARNESS" "$SCRATCH/distance_params.sem" "$SCRATCH"
cp "$SCRATCH/bounded_quantized.sem" "$OUT/bounded_quantized.sem"
cp "$SCRATCH/edge_fixed_quantized.sem" "$OUT/edge_fixed_quantized.sem"
cp "$SCRATCH/e4_bounded_quantized.sem" "$OUT/e4_bounded_quantized.sem"
cp "$SCRATCH/e4_edge_quantized.sem" "$OUT/e4_edge_quantized.sem"
cp "$SCRATCH/e4_caller_witness.sem" "$OUT/e4_caller_witness.sem"
cp "$SCRATCH/e4_caller_witness.dump" "$(dirname "$OUT")/e4_caller_witness.dump"
cp "$SCRATCH/coded_dimensions.sem" "$OUT/coded_dimensions.sem"
cp "$SCRATCH/quant_bias.sem" "$OUT/quant_bias.sem"
cp "$SCRATCH/srgb_transfer.sem" "$OUT/srgb_transfer.sem"
cp "$SCRATCH/distance_params.sem" "$OUT/distance_params.sem"
cp "$SCRATCH/distance_filters.sem" "$OUT/distance_filters.sem"
cp "$SCRATCH/dc_boundary.sem" "$OUT/dc_boundary.sem"
cp "$SCRATCH/dc_boundary.ppm" "$OUT/dc_boundary.ppm"
FLOWER="$LINKED/testdata/jxl/flower/flower.pnm"
python3 "$HERE/crop_ppm.py" "$FLOWER" "$OUT/flower_cfl_dc_d2_48x24.ppm" 1816 296 48 24
python3 "$HERE/crop_ppm.py" "$FLOWER" "$OUT/flower_resampled_d10_48x48.ppm" 1904 272 48 48
for spec in flower_1024:1 pixel_lifecycle_2057x521:1 flower_cfl_dc_d2_48x24:2 flower_resampled_d10_48x48:10; do
  name="${spec%%:*}"
  distance="${spec##*:}"
  "$HARNESS" encode "$OUT/$name.ppm" "$distance" "$SCRATCH/$name.jxl"
  "$HARNESS" pixel-stages "$OUT/$name.ppm" "$SCRATCH/$name.jxl" \
    "$SCRATCH/$name.ac.bin" "$SCRATCH/$name.dc.bin" "$SCRATCH/$name.stages.sem" "$distance"
  cp "$SCRATCH/$name.ac.bin" "$OUT/$name.ac.bin"
  cp "$SCRATCH/$name.dc.bin" "$OUT/$name.dc.bin"
  cp "$SCRATCH/$name.stages.sem" "$OUT/$name.stages.sem"
done
"$HERE/pin-check.sh" "$LINKED"
