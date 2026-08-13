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

# Valhalla sprawdza CMAKE_BUILD_TYPE wobec wlasnej listy, w ktorej zamiast
# MinSizeRel stoi literowka "MinRelSize" - podanie prawdziwej nazwy CMake'a
# zatrzymuje konfiguracje. Budujemy wiec jako Release i sami podmieniamy
# optymalizacje na rozmiar, bo o rozmiar .so tu chodzi, nie o ostatni procent
# czasu liczenia trasy.
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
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

# Protobuf jest tu dwustopniowy i inaczej sie nie da: .pb.cc generuje protoc
# dla HOSTA, a linkuje sie libprotobuf-lite dla ABI telefonu. Regula generujaca
# w protobuf-config.cmake wola target protobuf::protoc, ktorego instalacja
# skrosskompilowana nie zawiera (arm64-owy protoc i tak by sie nie uruchomil),
# wiec podstawiamy pod ta nazwe binarke hosta.
if(NOT TARGET protobuf::protoc)
  if(NOT Protobuf_PROTOC_EXECUTABLE)
    message(FATAL_ERROR "Podaj -DProtobuf_PROTOC_EXECUTABLE - protoc dla hosta, nie dla telefonu.")
  endif()
  add_executable(protobuf::protoc IMPORTED GLOBAL)
  set_target_properties(protobuf::protoc PROPERTIES
    IMPORTED_LOCATION "${Protobuf_PROTOC_EXECUTABLE}")
endif()

add_subdirectory("${VALHALLA_FFI_ROOT}/third_party/valhalla" valhalla EXCLUDE_FROM_ALL)

add_library(valhalla_ffi SHARED src/valhalla_ffi.cc)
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
