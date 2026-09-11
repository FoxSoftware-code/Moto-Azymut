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
DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.4}"
# Zmienna musi zniknac ze srodowiska, zanim cokolwiek ruszy. Clang czyta
# IPHONEOS_DEPLOYMENT_TARGET sam z siebie, wiec zostawiona w srodowisku
# przestawia na iOS takze build protoc-a DLA HOSTA - a ten linkuje sie
# z SDK macOS i konczy na "building for iOS, but linking in dylib built
# for macOS". Dalej prog systemu idzie juz wylacznie flaga CMake'a.
unset IPHONEOS_DEPLOYMENT_TARGET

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
# Nazwa MUSI zaczynac sie od "lib". CocoaPods robi z niej flage -l<nazwa bez lib>,
# a ld szuka wtedy pliku "lib<nazwa>.a" - archiwum bez tego przedrostka linker
# zwyczajnie mija, meldujac "library not found" mimo poprawnej sciezki -L.
# Przyrostek _merged zostaje, bo samo libvalhalla_ffi.a to juz nazwa skorupy
# w drzewie builda i jedno nadpisywaloby drugie.
merge() {
  local name="$1"
  # Z drzewa builda biora sie tylko biblioteki DLA URZADZENIA. Katalog
  # protobuf-host trzyma archiwa zbudowane dla macOS (protoc musi sie
  # uruchomic tutaj) - wciagniete do tego samego archiwum daja
  # "binaries with multiple platforms are not supported" dopiero na
  # xcframeworku. protobuf-target pomijamy, bo to drzewo posrednie:
  # ta sama biblioteka lezy juz zainstalowana w protobuf-prefix.
  # shellcheck disable=SC2046
  libtool -static -o "$BUILD/$name/libvalhalla_ffi_merged.a" \
    $(find "$BUILD/$name" -name '*.a' ! -name 'libvalhalla_ffi_merged.a' \
        ! -path "$BUILD/$name/protobuf-host/*" \
        ! -path "$BUILD/$name/protobuf-target/*")
}
merge device
merge simulator

rm -rf "$OUT"
xcodebuild -create-xcframework \
  -library "$BUILD/device/libvalhalla_ffi_merged.a" -headers "$HERE/valhalla_ffi/include" \
  -library "$BUILD/simulator/libvalhalla_ffi_merged.a" -headers "$HERE/valhalla_ffi/include" \
  -output "$OUT"

echo "gotowe: $OUT"
