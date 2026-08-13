#!/usr/bin/env bash
# Buduje valhalla_ffi.xcframework: arm64 na urzadzenie + arm64/x86_64 na symulator.
#
# Osobny skrypt, a nie krok CocoaPods, bo to kilkanascie minut na architekture -
# uruchamia sie przy podniesieniu wersji Valhalli, a nie przy kazdym `pod install`.
# Wynik jest w .gitignore: w repo siedza zrodla i przypiete SHA, nie binarki.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="${BUILD_DIR:-$HERE/build-ios}"
OUT="${OUT_DIR:-$HERE/../ios}/valhalla_ffi.xcframework"
DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-13.0}"

command -v cmake >/dev/null || { echo "brak cmake"; exit 1; }
[ -f "$HERE/third_party/valhalla/CMakeLists.txt" ] || {
  echo "brak submodulow: git submodule update --init --recursive"; exit 1; }

# Statycznie, nie dynamicznie: aplikacja na iOS ma jedna binarke, a dynamiczna
# biblioteka to osobny etap podpisywania i osobne miejsce, w ktorym cos moze
# nie trafic do paczki.
build() {
  local name="$1" sysroot="$2" archs="$3"
  cmake -S "$HERE/valhalla_ffi" -B "$BUILD/$name" -G Ninja \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="$sysroot" \
    -DCMAKE_OSX_ARCHITECTURES="$archs" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
    -DBUILD_SHARED_LIBS=OFF \
    -DVALHALLA_FFI_STATIC=ON \
    -DCMAKE_BUILD_TYPE=Release
  cmake --build "$BUILD/$name" --target valhalla_ffi --parallel
}

build device iphoneos arm64
build simulator iphonesimulator "arm64;x86_64"

# Biblioteka statyczna nie wciaga swoich zaleznosci: libvalhalla_ffi.a sama
# w sobie ma tylko skorupe, a obok leza libvalhalla.a i libprotobuf-lite.a.
# Konsument (podspec) ma dostac JEDNO archiwum, wiec sklejamy je libtoolem.
merge() {
  local name="$1"
  # shellcheck disable=SC2046
  libtool -static -o "$BUILD/$name/valhalla_ffi_merged.a" \
    $(find "$BUILD/$name" -name '*.a' ! -name 'valhalla_ffi_merged.a')
}
merge device
merge simulator

rm -rf "$OUT"
xcodebuild -create-xcframework \
  -library "$BUILD/device/valhalla_ffi_merged.a" -headers "$HERE/valhalla_ffi/include" \
  -library "$BUILD/simulator/valhalla_ffi_merged.a" -headers "$HERE/valhalla_ffi/include" \
  -output "$OUT"

echo "gotowe: $OUT"
