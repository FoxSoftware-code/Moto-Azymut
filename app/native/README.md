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

**To wazy okolo 1,8 GB**, z czego wiekszosc to modularny Boost (161 repozytoriow).
Taka jest cena zdania "buduje sie ze zrodel, bez sieci" - i dlatego jest to krok
osobny, a nie czesc zwyklego klonowania. Poza submodulami build potrzebuje na
maszynie tylko `cmake`, `ninja` i `pkg-config` (tego ostatniego wymaga sama
Valhalla, choc przy naszym zestawie opcji nie ma juz czego szukac).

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
jesli sie go przemilczy. Robi to za nas `CMakeLists.txt` - Gradle wola go bez
zadnych flag - ale warto wiedziec, co sie tam dzieje. Potrzebne sa **dwie**
postacie protobufa:

- `protoc` dla **hosta** - generuje `.pb.cc` z `proto/descriptors/*.proto`,
- `libprotobuf-lite` dla **ABI telefonu** - do linkowania.

Regula generujaca w `protobuf-config.cmake` wola target `protobuf::protoc`,
ktorego instalacja skrosskompilowana nie zawiera (arm64-owy `protoc` i tak
by sie na hoscie nie uruchomil), dlatego `CMakeLists.txt` podstawia pod te
nazwe binarke hosta z `-DProtobuf_PROTOC_EXECUTABLE`.

Deskryptory Valhalli maja `optimize_for = LITE_RUNTIME`, wiec wystarcza
`libprotobuf-lite`.

Oba builda ida w czasie **konfiguracji**, a nie przez `ExternalProject`, bo
Valhalla wola `find_package(Protobuf REQUIRED)` juz przy konfiguracji -
gotowa instalacja musi wiec istniec wczesniej. Drugi przebieg jest darmowy.

## Boost jest modularny

Superprojekt `boostorg/boost` trzyma naglowki w `libs/<lib>/include`, a nie
w jednym drzewie `boost/` - to drzewo powstaje dopiero po `b2 headers`.
Zamiast budowac `b2` tylko po to, zeby przestawil symlinki,
`cmake/FindBoost.cmake` sklada liste katalogow i oddaje ja jako
`Boost::boost`. Valhalla linkuje wylacznie ten target i uzywa samych
naglowkow, wiec to wystarcza.

Jedna pulapka warta zapamietania: submodulow Boosta **nie wolno** inicjowac
plytko (`--depth 1`) ani przez `depinst.py`. Jedno i drugie wyciaga czubki
galezi zamiast SHA przypietych przez superprojekt i skonczy sie mieszanka
wersji, ktora kompiluje sie do pierwszego dziwnego bledu. Poprawnie jest
zwyczajnie: `git submodule update --init --recursive`.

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
  -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release
cmake --build build-arm64 --target valhalla_ffi --parallel
```

Zadnych flag od zaleznosci: protobuf i Boost ida z submodulow, a protoc dla
hosta buduje sie sam przy pierwszej konfiguracji. Dokladnie ta sama komenda
wychodzi z Gradle'a.

Zmierzone na M-serii, osiem rdzeni, build od zera (razem z protobufem dla hosta
i dla urzadzenia): **1 min 33 s**, `.so` **7,7 MB po strippingu**. Publiczne
pozostaja dokladnie cztery symbole (`llvm-nm -D --defined-only`) - pilnuje tego
job "Warstwa natywna" w CI, razem z progiem rozmiaru 20 MB.

## Recznie, na iOS

`./build_ios.sh` sklada `valhalla_ffi.xcframework` (arm64 na urzadzenie,
arm64/x86_64 na symulator) i kladzie go w `app/ios/`, skad bierze go
warunkowy wpis w `Podfile`. Biblioteka jest **statyczna**, wiec skrypt
skleja libtoolem wszystkie `.a` w jedno archiwum - inaczej konsument
dostalby sama skorupe bez Valhalli w srodku.

Podspec ma `-Wl,-u,_valhalla_ffi_create` (i trzy pozostale), bo przy
linkowaniu statycznym Dart siega po `DynamicLibrary.process()`, a linker
Apple wycina symbole, ktorych nikt nie wola z kodu natywnego. Bez tego
wszystko sie kompiluje, a "symbol not found" wychodzi dopiero na telefonie.

## Czego tu jeszcze nie ma

- **iOS nie byl budowany.** `build_ios.sh` i podspec sa napisane, ale nikt
  ich nie uruchomil - `xcframework` nie powstal ani razu.
- **Uruchomienie na fizycznym urzadzeniu.** Skorupa liczy trase z kafli
  Andory przez `tile_extract` (sprawdzone na hoscie), ale `dlopen`, czas
  startu aktora na tarze wielkosci wojewodztwa i zuzycie pamieci przy petli
  z osmioma kandydatami weryfikuje dopiero telefon.
- **Tylko arm64-v8a.** 32-bitowa przestrzen adresowa konczy sie szybciej niz
  kafle routingu czytane przez mmap, wiec `armeabi-v7a` swiadomie odpada -
  telefon bez arm64 dostaje aplikacje bez silnika offline, nie awarie.
