#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACKAGE="$ROOT/macos/PeopleAnalysis"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/people-engine-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

verify_hash() {
  local expected="$1"
  local file="$2"
  local actual
  actual="$(shasum -a 256 "$file" | awk '{print $1}')"
  if [[ "$actual" != "$expected" ]]; then
    echo "SHA-256 mismatch for $file: expected $expected, got $actual" >&2
    exit 1
  fi
}

fetch_pinned() {
  local url="$1"
  local expected="$2"
  local destination="$3"
  curl --fail --location --retry 2 --output "$destination" "$url"
  verify_hash "$expected" "$destination"
}

CMAKE_ARCHIVE="$WORK/cmake.tar.gz"
OPENCV_ARCHIVE="$WORK/opencv.tar.gz"
HNSW_ARCHIVE="$WORK/hnswlib.tar.gz"
fetch_pinned \
  "https://github.com/Kitware/CMake/releases/download/v3.31.12/cmake-3.31.12-macos-universal.tar.gz" \
  "799af7fd545db9bf1b9cfe72f8095880e727a2d4e0df0e3dffc3bc7b95c2d3b0" \
  "$CMAKE_ARCHIVE"
fetch_pinned \
  "https://github.com/opencv/opencv/archive/refs/tags/4.13.0.tar.gz" \
  "1d40ca017ea51c533cf9fd5cbde5b5fe7ae248291ddf2af99d4c17cf8e13017d" \
  "$OPENCV_ARCHIVE"
fetch_pinned \
  "https://github.com/nmslib/hnswlib/archive/refs/tags/v0.8.0.tar.gz" \
  "cf61d7dd8dc9bfba7f4abe0ed26698e90ac9f49a0badb2e1b0f3ba89b72cf3bb" \
  "$HNSW_ARCHIVE"

verify_hash \
  "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4" \
  "$PACKAGE/models/face_detection_yunet_2023mar.onnx"
verify_hash \
  "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79" \
  "$PACKAGE/models/face_recognition_sface_2021dec.onnx"

tar -xzf "$CMAKE_ARCHIVE" -C "$WORK"
tar -xzf "$OPENCV_ARCHIVE" -C "$WORK"
tar -xzf "$HNSW_ARCHIVE" -C "$WORK"
CMAKE="$WORK/cmake-3.31.12-macos-universal/CMake.app/Contents/bin/cmake"
OPENCV_SOURCE="$WORK/opencv-4.13.0"

build_architecture() {
  local architecture="$1"
  local build_directory="$WORK/build-$architecture"
  "$CMAKE" -S "$OPENCV_SOURCE" -B "$build_directory" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_STANDARD=14 \
    -DCMAKE_OSX_ARCHITECTURES="$architecture" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=10.15 \
    -DBUILD_LIST=core,imgproc,dnn,objdetect \
    -DBUILD_opencv_world=OFF \
    -DBUILD_opencv_gapi=OFF \
    -DBUILD_opencv_apps=OFF \
    -DBUILD_TESTS=OFF \
    -DBUILD_PERF_TESTS=OFF \
    -DBUILD_EXAMPLES=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_opencv_python2=OFF \
    -DBUILD_opencv_python3=OFF \
    -DBUILD_opencv_java=OFF \
    -DBUILD_opencv_js=OFF \
    -DBUILD_opencv_imgcodecs=OFF \
    -DBUILD_opencv_videoio=OFF \
    -DWITH_ADE=OFF \
    -DWITH_OPENCL=OFF \
    -DWITH_FFMPEG=OFF \
    -DWITH_GSTREAMER=OFF \
    -DWITH_AVFOUNDATION=OFF \
    -DWITH_JPEG=OFF \
    -DWITH_PNG=OFF \
    -DWITH_TIFF=OFF \
    -DWITH_WEBP=OFF \
    -DWITH_OPENJPEG=OFF \
    -DWITH_OPENEXR=OFF \
    -DWITH_PROTOBUF=ON \
    -DOPENCV_DOWNLOAD_TRIES_LIST=1 \
    -DOPENCV_DOWNLOAD_PATH="$WORK/download-cache"
  "$CMAKE" --build "$build_directory" --target opencv_objdetect \
    --parallel "$(sysctl -n hw.logicalcpu)"
}

build_architecture arm64
build_architecture x86_64

create_combined_archive() {
  local architecture="$1"
  local build_directory="$WORK/build-$architecture"
  local archives=(
    "$build_directory/lib/libopencv_core.a"
    "$build_directory/lib/libopencv_imgproc.a"
    "$build_directory/lib/libopencv_dnn.a"
    "$build_directory/lib/libopencv_objdetect.a"
    "$build_directory/lib/libopencv_features2d.a"
    "$build_directory/lib/libopencv_calib3d.a"
    "$build_directory/lib/libopencv_flann.a"
    "$build_directory/3rdparty/lib/liblibprotobuf.a"
  )
  local tegra_library="$build_directory/3rdparty/lib/libtegra_hal.a"
  if [[ -f "$tegra_library" ]]; then
    archives+=("$tegra_library")
  fi
  libtool -static -o "$WORK/libpeople-opencv-$architecture.a" "${archives[@]}"
}

create_combined_archive arm64
create_combined_archive x86_64
lipo -create \
  "$WORK/libpeople-opencv-arm64.a" \
  "$WORK/libpeople-opencv-x86_64.a" \
  -output "$PACKAGE/vendor/opencv/lib/libpeople_opencv.a"

mkdir -p "$PACKAGE/vendor/opencv/include/opencv2"
"$CMAKE" --install "$WORK/build-arm64" --prefix "$WORK/install-arm64"
cp -R "$WORK/install-arm64/include/opencv4/opencv2/." \
  "$PACKAGE/vendor/opencv/include/opencv2/"
mkdir -p "$PACKAGE/vendor/hnswlib/hnswlib"
cp -R "$WORK/hnswlib-0.8.0/hnswlib/." \
  "$PACKAGE/vendor/hnswlib/hnswlib/"

echo "Built offline OpenCV package:"
lipo -info "$PACKAGE/vendor/opencv/lib/libpeople_opencv.a"
shasum -a 256 "$PACKAGE/vendor/opencv/lib/libpeople_opencv.a"
