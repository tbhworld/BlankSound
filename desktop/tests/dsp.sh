#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../macos"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for test in Filter Engine ProEngine Signature Equalizer; do
    "${CC:-cc}" -O3 -DBS_PORTABLE Sources/DSP.c "Tests/$test.c" -lm -o "$tmp/$test"
    "$tmp/$test"
done
