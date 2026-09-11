# libvalhalla_ffi - cienka skorupa C nad Valhalla, budowana ZE ZRODEL.
#
# Gotowy AAR z Mavena bylby prostszy, ale to blob: F-Droid go nie zbuduje,
# a caly projekt stoi na tym, ze da sie go zbudowac z zrodel bez sieci.
# Dlatego Valhalla i protobuf sa submodulami, a nie zaleznoscia pobierana
# w trakcie konfiguracji (zadnego FetchContent).
cmake_minimum_required(VERSION 3.22)
project(valhalla_ffi CXX)

# Valhalla 3.8 stoi na C++20 (std::span w graphtile.h, std::format w logging.h),
# wiec skorupa musi kompilowac sie tym samym standardem - inaczej wywala sie
# na pierwszym naglowku, ktory dolacza.
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

set(VALHALLA_FFI_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/..")

# Ninja domyslnie odpala tyle kompilacji, ile jest rdzeni. Jednostka kompilacji
# Valhalli ciagnie za soba naglowki Boosta i bierze ~1-2 GB, wiec na 12 rdzeniach
# i 16 GB RAM maszyna wchodzi w swap: pojedynczy clang++ zyje wtedy godzinami
# zamiast sekund, a caly build - doba. Pula ogranicza rownoleglosc do liczby
# procesow, ktore mieszcza sie w pamieci; na wiekszej maszynie wystarczy podniesc
# -DVALHALLA_FFI_COMPILE_JOBS.
set(VALHALLA_FFI_COMPILE_JOBS "4" CACHE STRING "Rownoczesne kompilacje przy budowie Valhalli")
set_property(GLOBAL PROPERTY JOB_POOLS
  valhalla_compile=${VALHALLA_FFI_COMPILE_JOBS}
  valhalla_link=1)
set(CMAKE_JOB_POOL_COMPILE valhalla_compile)
set(CMAKE_JOB_POOL_LINK valhalla_link)

# Valhalla sprawdza CMAKE_BUILD_TYPE wobec wlasnej listy, w ktorej zamiast
# MinSizeRel stoi literowka "MinRelSize" - podanie prawdziwej nazwy CMake'a
# zatrzymuje konfiguracje. Budujemy wiec jako Release i sami podmieniamy
# optymalizacje na rozmiar, bo o rozmiar .so tu chodzi, nie o ostatni procent
# czasu liczenia trasy.
# Gradle podaje typ mala litera ("release"/"debug"), a porownanie w Valhalli
# jest czule na wielkosc liter - bez tej normalizacji konfiguracja zatrzymuje
# sie na "Unrecognized build type".
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
else()
  string(TOLOWER "${CMAKE_BUILD_TYPE}" _build_type_lower)
  if(_build_type_lower STREQUAL "debug")
    set(CMAKE_BUILD_TYPE Debug CACHE STRING "" FORCE)
  elseif(_build_type_lower STREQUAL "relwithdebinfo")
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
  elseif(_build_type_lower STREQUAL "none")
    set(CMAKE_BUILD_TYPE None CACHE STRING "" FORCE)
  else()
    # release, minsizerel i wszystko inne -> Release; rozmiar .so i tak
    # wymuszamy ponizej flagami -Os.
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
  endif()
endif()
set(CMAKE_CXX_FLAGS_RELEASE "-Os -DNDEBUG" CACHE STRING "" FORCE)
set(CMAKE_C_FLAGS_RELEASE "-Os -DNDEBUG" CACHE STRING "" FORCE)

# Wszystko, co Valhalla umie robic poza liczeniem trasy na gotowych kaflach,
# jest tu wylaczone - i to nie dla rozmiaru, tylko dla zaleznosci:
#   DATA_TOOLS odcina luajit, GEOS, spatialite, sqlite i expat (kafle buduje
#     serwer, telefon je tylko czyta),
#   SERVICES odcina prime_server, HTTP odcina curl,
#   GEOTIFF i LZ4 odcinaja libtiff i liblz4 - zadnej z tych bibliotek nie
#     chcemy krosskompilowac pod NDK po to, zeby lezala nieuzywana.
set(ENABLE_TOOLS OFF CACHE BOOL "" FORCE)
set(ENABLE_DATA_TOOLS OFF CACHE BOOL "" FORCE)
set(ENABLE_SERVICES OFF CACHE BOOL "" FORCE)
set(ENABLE_HTTP OFF CACHE BOOL "" FORCE)
set(ENABLE_PYTHON_BINDINGS OFF CACHE BOOL "" FORCE)
set(ENABLE_NODE_BINDINGS OFF CACHE BOOL "" FORCE)
set(ENABLE_TESTS OFF CACHE BOOL "" FORCE)
set(ENABLE_BENCHMARKS OFF CACHE BOOL "" FORCE)
set(ENABLE_GEOTIFF OFF CACHE BOOL "" FORCE)
set(ENABLE_LZ4 OFF CACHE BOOL "" FORCE)
set(ENABLE_CCACHE OFF CACHE BOOL "" FORCE)
set(ENABLE_SINGLE_FILES_WERROR OFF CACHE BOOL "" FORCE)
# Naglowki z third_party/ Valhalli zamiast szukania ich w systemie: pod NDK
# nie ma czego znalezc, a wersje maja byc przypiete razem z reszta.
set(PREFER_EXTERNAL_DEPS OFF CACHE BOOL "" FORCE)
set(ENABLE_STATIC_LIBRARY_MODULES ON CACHE BOOL "" FORCE)

# Naglowki Boosta z submodulu zamiast systemowych - patrz cmake/FindBoost.cmake.
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")

# --- Protobuf: dwa builda, bo inaczej sie nie da --------------------------------
#
# Potrzebne sa DWIE postacie tej samej biblioteki: protoc dla HOSTA (generuje
# .pb.cc z proto/descriptors/*.proto) i libprotobuf-lite dla ABI TELEFONU
# (do linkowania). Arm64-owy protoc nie uruchomilby sie na maszynie budujacej,
# a hostowa biblioteka nie zlinkuje sie do .so.
#
# Oba builda ida w czasie KONFIGURACJI, a nie przez ExternalProject, bo Valhalla
# wola find_package(Protobuf REQUIRED) juz przy konfiguracji - gotowa instalacja
# musi wiec istniec wczesniej. Efekt uboczny jest pozadany: Gradle wola ten plik
# bez zadnych dodatkowych flag, a drugi przebieg jest darmowy (warunek EXISTS).
set(PROTOBUF_SOURCE_DIR "${VALHALLA_FFI_ROOT}/third_party/protobuf")
set(PROTOBUF_PREFIX "${CMAKE_BINARY_DIR}/protobuf-prefix")
set(PROTOC_HOST "${CMAKE_BINARY_DIR}/protobuf-host/protoc")

if(NOT EXISTS "${PROTOBUF_SOURCE_DIR}/CMakeLists.txt")
  message(FATAL_ERROR "Brak submodulu protobufa. Uruchom: git submodule update --init --recursive")
endif()

set(_protobuf_common_args
  -Dprotobuf_BUILD_TESTS=OFF
  -Dprotobuf_BUILD_SHARED_LIBS=OFF
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON)

if(NOT EXISTS "${PROTOC_HOST}")
  message(STATUS "Buduje protoc dla hosta (jednorazowo)")
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -S "${PROTOBUF_SOURCE_DIR}" -B "${CMAKE_BINARY_DIR}/protobuf-host"
            -DCMAKE_BUILD_TYPE=Release ${_protobuf_common_args}
    RESULT_VARIABLE _res OUTPUT_QUIET)
  if(NOT _res EQUAL 0)
    message(FATAL_ERROR "Konfiguracja protoc dla hosta nie powiodla sie")
  endif()
  execute_process(
    COMMAND "${CMAKE_COMMAND}" --build "${CMAKE_BINARY_DIR}/protobuf-host" --target protoc --parallel "${VALHALLA_FFI_COMPILE_JOBS}"
    RESULT_VARIABLE _res OUTPUT_QUIET)
  if(NOT _res EQUAL 0)
    message(FATAL_ERROR "Build protoc dla hosta nie powiodl sie")
  endif()
endif()

if(NOT EXISTS "${PROTOBUF_PREFIX}/lib/libprotobuf-lite.a")
  message(STATUS "Buduje protobuf dla ${CMAKE_SYSTEM_NAME}/${CMAKE_ANDROID_ARCH_ABI} (jednorazowo)")
  set(_protobuf_target_args)
  if(CMAKE_TOOLCHAIN_FILE)
    list(APPEND _protobuf_target_args
      "-DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}"
      "-DANDROID_ABI=${ANDROID_ABI}"
      "-DANDROID_PLATFORM=${ANDROID_PLATFORM}"
      "-DANDROID_STL=${ANDROID_STL}")
  elseif(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    # Na iOS nie ma pliku toolchainu - krosskompilacje opisuja same zmienne
    # CMake'a, a podkonfiguracja ich nie dziedziczy. Bez przepisania ich tutaj
    # protobuf dla "urzadzenia" buduje sie dla macOS i wychodzi to dopiero przy
    # sklejaniu xcframeworka jako "binaries with multiple platforms".
    # Srednik w liscie architektur ("arm64;x86_64" dla symulatora) rozpadlby sie
    # w execute_process na dwa osobne argumenty - podkonfiguracja dostalaby
    # sam arm64 i bezpanskie "x86_64". Escape zostawia go w jednym -D.
    string(REPLACE ";" "\\;" _ios_archs "${CMAKE_OSX_ARCHITECTURES}")
    list(APPEND _protobuf_target_args
      "-DCMAKE_SYSTEM_NAME=iOS"
      "-DCMAKE_OSX_SYSROOT=${CMAKE_OSX_SYSROOT}"
      "-DCMAKE_OSX_ARCHITECTURES=${_ios_archs}"
      "-DCMAKE_OSX_DEPLOYMENT_TARGET=${CMAKE_OSX_DEPLOYMENT_TARGET}")
  endif()
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -S "${PROTOBUF_SOURCE_DIR}" -B "${CMAKE_BINARY_DIR}/protobuf-target"
            -DCMAKE_BUILD_TYPE=Release ${_protobuf_common_args} ${_protobuf_target_args}
            -Dprotobuf_BUILD_PROTOC_BINARIES=OFF
            "-DCMAKE_INSTALL_PREFIX=${PROTOBUF_PREFIX}"
    RESULT_VARIABLE _res OUTPUT_QUIET)
  if(NOT _res EQUAL 0)
    message(FATAL_ERROR "Konfiguracja protobufa dla urzadzenia nie powiodla sie")
  endif()
  execute_process(
    COMMAND "${CMAKE_COMMAND}" --build "${CMAKE_BINARY_DIR}/protobuf-target" --target install --parallel "${VALHALLA_FFI_COMPILE_JOBS}"
    RESULT_VARIABLE _res OUTPUT_QUIET)
  if(NOT _res EQUAL 0)
    message(FATAL_ERROR "Build protobufa dla urzadzenia nie powiodl sie")
  endif()
endif()

# Deskryptory Valhalli maja optimize_for = LITE_RUNTIME, wiec wystarcza
# libprotobuf-lite - i tylko ona wchodzi do .so.
set(Protobuf_PROTOC_EXECUTABLE "${PROTOC_HOST}" CACHE FILEPATH "" FORCE)
list(APPEND CMAKE_FIND_ROOT_PATH "${PROTOBUF_PREFIX}")
list(APPEND CMAKE_PREFIX_PATH "${PROTOBUF_PREFIX}")

# Regula generujaca w protobuf-config.cmake wola target protobuf::protoc, ktorego
# instalacja skrosskompilowana nie zawiera - podstawiamy pod te nazwe hosta.
if(NOT TARGET protobuf::protoc)
  add_executable(protobuf::protoc IMPORTED GLOBAL)
  set_target_properties(protobuf::protoc PROPERTIES IMPORTED_LOCATION "${PROTOC_HOST}")
endif()

add_subdirectory("${VALHALLA_FFI_ROOT}/third_party/valhalla" valhalla EXCLUDE_FROM_ALL)

# Na Androidzie .so obok aplikacji, na iOS statyczna biblioteka w binarce -
# stad przelacznik zamiast dwoch plikow CMake.
option(VALHALLA_FFI_STATIC "Buduj jako biblioteke statyczna (iOS)" OFF)
if(VALHALLA_FFI_STATIC)
  add_library(valhalla_ffi STATIC src/valhalla_ffi.cc)
else()
  add_library(valhalla_ffi SHARED src/valhalla_ffi.cc)
endif()
target_include_directories(valhalla_ffi PUBLIC include)
target_link_libraries(valhalla_ffi PRIVATE valhalla)

# Rozmiar .so decyduje o tym, czy aplikacja miesci sie w APK: kod jest ciety
# per funkcja i sekcja, a widoczne zostaja wylacznie cztery symbole naglowka.
target_compile_options(valhalla_ffi PRIVATE
  -Os -fvisibility=hidden -fvisibility-inlines-hidden
  -ffunction-sections -fdata-sections)
if(ANDROID)
  target_link_options(valhalla_ffi PRIVATE
    -Wl,--gc-sections
    -Wl,--exclude-libs,ALL
    # Androidy z jadrem 16 KB stron nie zaladuja biblioteki wyrownanej do 4 KB.
    -Wl,-z,max-page-size=16384)
endif()
