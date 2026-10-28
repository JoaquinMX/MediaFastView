#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FLUTTER_BIN="${FLUTTER_BIN:-$(command -v flutter)}"
FLUTTER_ROOT="$(cd "$(dirname "$FLUTTER_BIN")/.." && pwd)"
FRAMEWORK_DIR="$FLUTTER_ROOT/bin/cache/artifacts/engine/darwin-x64/FlutterMacOS.xcframework/macos-arm64_x86_64"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/people-index-benchmark.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

if [[ ! -d "$FRAMEWORK_DIR/FlutterMacOS.framework" ]]; then
  echo "FlutterMacOS universal framework not found at $FRAMEWORK_DIR" >&2
  exit 1
fi

xcrun clang++ \
  -arch arm64 \
  -arch x86_64 \
  -mmacosx-version-min=10.15 \
  -fobjc-arc \
  -O2 \
  -std=c++14 \
  -I "$ROOT/macos/Runner" \
  -isystem "$ROOT/macos/PeopleAnalysis/vendor/opencv/include" \
  -isystem "$ROOT/macos/PeopleAnalysis/vendor/hnswlib" \
  -F "$FRAMEWORK_DIR" \
  "$ROOT/scripts/people/people_index_benchmark.mm" \
  "$ROOT/macos/Runner/PeopleAnalysisEngine.mm" \
  -L "$ROOT/macos/PeopleAnalysis/vendor/opencv/lib" \
  -lpeople_opencv \
  -framework FlutterMacOS \
  -framework Foundation \
  -framework CoreGraphics \
  -framework ImageIO \
  -framework Accelerate \
  -lz \
  -Wl,-rpath,"$FRAMEWORK_DIR" \
  -o "$BUILD_DIR/people_index_benchmark"

read -r -a benchmark_modes <<< "${PEOPLE_BENCH_MODES:-index-only combined}"
read -r -a benchmark_architectures <<< "${PEOPLE_BENCH_ARCHITECTURES:-arm64 x86_64}"
for mode in "${benchmark_modes[@]}"; do
  for architecture in "${benchmark_architectures[@]}"; do
    echo "Running $architecture $mode native index benchmark"
    arch "-$architecture" "$BUILD_DIR/people_index_benchmark" \
      "$ROOT/macos/PeopleAnalysis/models" \
      "$ROOT/test/features/collections/data/people/largest_selfie.jpg" \
      "$mode"
  done
done
