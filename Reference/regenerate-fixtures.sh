#!/usr/bin/env bash
# Regenerates every committed fixture in place and fails if any byte changes.
#
#   LIBJXL_DIR=<pinned libjxl checkout> Reference/regenerate-fixtures.sh
#
# Run Reference/build-harness.sh first. Runs every Reference/make_*.sh in
# byte order (make_jpeg_fixtures.sh writes inputs later make_jpeg_* scripts
# read), so a new generator joins by being runnable with no arguments;
# `exceptions` below covers the rest. The make_*.py files are helpers the shell
# generators call; one no generator calls fails the run. Every script runs even
# after a failure; the run then fails if any script failed or if anything under
# Tests/ or Reference/provenance.tsv differs from HEAD.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BUILD="$HERE/build/harness"

: "${LIBJXL_DIR:?set LIBJXL_DIR to the pinned libjxl checkout}"
"$HERE/pin-check.sh" "$LIBJXL_DIR" >/dev/null
if [ -z "${JPEG_PREFIX:-}" ] && command -v brew >/dev/null; then
	JPEG_PREFIX="$(brew --prefix jpeg-turbo 2>/dev/null || true)"
fi
export LIBJXL_DIR JPEG_PREFIX JXL_SOURCE="$LIBJXL_DIR"

watched=(Tests Reference/provenance.tsv)
if [ -n "$(git -C "$ROOT" status --porcelain -- "${watched[@]}")" ]; then
	echo "Tests/ or Reference/provenance.tsv has local changes; commit or remove them first." >&2
	exit 1
fi

# Arguments for a generator that needs them; "skip" skips it.
exceptions() {
	case "$1" in
	make_corpus.sh) echo skip ;; # writes the gitignored measurement corpus, not fixtures
	make_icc_family_fixtures.sh) echo "$BUILD/libjxl $LIBJXL_DIR/testdata $BUILD" ;;
	esac
}

mkdir -p "$HERE/build"
failed=()
for helper in "$HERE"/make_*.py; do
	name="$(basename "$helper")"
	if ! grep -qF "$name" "$HERE"/make_*.sh; then
		echo "FAIL $name: no make_*.sh calls it" >&2
		failed+=("$name")
	fi
done

while IFS= read -r script; do
	name="$(basename "$script")"
	arguments="$(exceptions "$name")"
	if [ "$arguments" = skip ]; then
		echo "SKIP $name"
		continue
	fi
	# shellcheck disable=SC2086
	if bash "$script" $arguments >"$HERE/build/regenerate-$name.log" 2>&1; then
		echo "RAN  $name"
	else
		echo "FAIL $name (log: Reference/build/regenerate-$name.log)" >&2
		failed+=("$name")
	fi
done < <(find "$HERE" -maxdepth 1 -name 'make_*.sh' | LC_ALL=C sort)

changes="$(git -C "$ROOT" status --porcelain -- "${watched[@]}")"
if [ -n "$changes" ]; then
	echo "Regenerated fixtures differ from HEAD:" >&2
	echo "$changes" >&2
fi
if [ "${#failed[@]}" -ne 0 ] || [ -n "$changes" ]; then
	exit 1
fi
echo "All fixtures reproduce."
