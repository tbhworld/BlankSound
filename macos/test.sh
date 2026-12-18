#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
clang -target arm64-apple-macosx15.0 -O3 -c Sources/DSP.c -o "$tmp/dsp.o"
swiftc -framework Accelerate -import-objc-header Sources/DSP.h "$tmp/dsp.o" -swift-version 5 -target arm64-apple-macosx15.0 -parse-as-library Sources/Transport/*.swift Sources/Tap/*.swift Sources/{Language,BatteryRuntime,AirPods,Session,XM5,Hardware,Engine4,Mix,Signature,Assistant,Player,MediaProfile,Studio}.swift Tests/Checks.swift Tests/StudioChecks.swift Tests/SignatureChecks.swift -o "$tmp/check"
"$tmp/check"
clang -framework Accelerate -O2 Sources/DSP.c Tests/Filter.c -o "$tmp/filter"
"$tmp/filter"

clang -framework Accelerate -O3 Sources/DSP.c Tests/Engine.c -o "$tmp/engine"
"$tmp/engine"

clang -framework Accelerate -O3 Sources/DSP.c Tests/ProEngine.c -o "$tmp/pro"
"$tmp/pro"
clang -framework Accelerate -O3 Sources/DSP.c Tests/Signature.c -o "$tmp/signature"
"$tmp/signature"

clang -framework Accelerate -O3 Sources/DSP.c Tests/Equalizer.c -o "$tmp/eq"
"$tmp/eq"
