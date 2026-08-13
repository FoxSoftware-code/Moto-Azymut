# Warstwa natywna: silnik offline

`libvalhalla_ffi.so` to cztery symbole C nad `valhalla::tyr::actor_t`. Cala
reszta routingu offline jest w Darcie i ma testy bez urzadzenia - tutaj
siedzi wylacznie to, czego w Darcie napisac sie nie da.

Valhalla wchodzi **ze zrodel, jako submodul**. Gotowy AAR z Mavena bylby
prostszy, ale to blob: F-Droid go nie zbuduje, a caly projekt stoi na tym,
ze da sie go zbudowac z zrodel i bez sieci.

```
git submodule update --init --recursive
```

Bez tego kroku aplikacja buduje sie tak jak wczesniej, tylko bez silnika:
`build.gradle.kts` sprawdza obecnosc submodulu, a UI mowi wprost, ze ta
wersja aplikacji nie ma silnika routingu. Brak natywki nie jest awaria -
dokladnie tak samo brak `tippecanoe` w pipelinie odbiera jedna warstwe mapy,
a nie caly build.

## Przypieta wersja

`VALHALLA_VERSION` jest jednym zrodlem prawdy dla trzech miejsc: submodulu,
obrazu w `scripts/build-data.sh` i assetu `app/assets/valhalla/config.json`.
Format kafli zmienia sie miedzy wersjami minor, a rozjazd nie objawia sie
bledem - silnik wstaje i "nie zna zadnej drogi". Najgorszy mozliwy tryb
awarii, bo cichy i wygladajacy jak brak drogi w OSM.

## Protobuf jest dwustopniowy

To jedyny nieoczywisty fragment budowania i zarazem ten, ktory wywala build,
jesli sie go przemilczy. Potrzebne sa **dwie** postacie protobufa:

- `protoc` dla **hosta** - generuje `.pb.cc` z `proto/descriptors/*.proto`,
- `libprotobuf-lite` dla **ABI telefonu** - do linkowania.

Regula generujaca w `protobuf-config.cmake` wola target `protobuf::protoc`,
ktorego instalacja skrosskompilowana nie zawiera (arm64-owy `protoc` i tak
by sie na hoscie nie uruchomil), dlatego `CMakeLists.txt` podstawia pod te
nazwe binarke hosta z `-DProtobuf_PROTOC_EXECUTABLE`.

Deskryptory Valhalli maja `optimize_for = LITE_RUNTIME`, wiec wystarcza
`libprotobuf-lite`.

## Co jest wylaczone i dlaczego

`ENABLE_DATA_TOOLS=OFF` odcina luajit, GEOS, spatialite, sqlite i expat -
kafle buduje serwer, telefon je tylko czyta. `ENABLE_SERVICES=OFF` odcina
prime_server, `ENABLE_HTTP=OFF` curla, `ENABLE_GEOTIFF=OFF` i
`ENABLE_LZ4=OFF` libtiff i liblz4. Zadnej z tych bibliotek nie chcemy
krosskompilowac pod NDK po to, zeby lezala nieuzywana.

Valhalla 3.8 wymaga **C++20** (`std::span` w `graphtile.h`, `std::format`
w `logging.h`) i nie zna typu builda `MinSizeRel` - jej wlasna lista ma
literowke `MinRelSize`, wiec budujemy jako `Release` z podmieniona flaga
optymalizacji na `-Os`.

## Recznie, na Androida (arm64)

```sh
NDK=$ANDROID_HOME/ndk/27.0.12077973
cmake -S app/native/valhalla_ffi -B build-arm64 -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24 \
  -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_FIND_ROOT_PATH=<protobuf-dla-androida> \
  -DProtobuf_PROTOC_EXECUTABLE=<protoc-hosta> \
  -DBoost_INCLUDE_DIR=<naglowki-boosta>
cmake --build build-arm64 --target valhalla_ffi -j 8
```

Zmierzone na M-serii, osiem rdzeni, build od zera: **9 min 24 s**,
`.so` **100 MB przed strippingiem, 7,0 MB po**. Publiczne pozostaja dokladnie
cztery symbole (`llvm-nm -D --defined-only`).

## Czego tu jeszcze nie ma

- **Boost i protobuf nie sa jeszcze submodulami.** Spike uzyl naglowkow
  Boosta z systemu i protobufa 3.21.12 zbudowanego obok. Do domkniecia
  historii "buduje sie bez sieci" obie zaleznosci musza wejsc tak samo, jak
  weszla Valhalla.
- **iOS** - `build_ios.sh` i `valhalla_ffi.xcframework`. Przy linkowaniu
  statycznym linker Apple wycina nieuzywane symbole, wiec podspec bedzie
  musial miec `-Wl,-u,_valhalla_ffi_create` (i trzy pozostale). Bez tego
  wszystko sie kompiluje, a "symbol not found" wychodzi dopiero na telefonie.
- **Uruchomienie na fizycznym urzadzeniu.** Skorupa liczy trase z kafli
  Andory przez `tile_extract` (sprawdzone na hoscie), ale `dlopen` i czas
  startu aktora na 200 MB tarze weryfikuje dopiero telefon.
