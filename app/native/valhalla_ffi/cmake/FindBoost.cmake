# Boost z submodulu, w ukladzie modularnym.
#
# Superprojekt boostorg/boost trzyma naglowki w libs/<lib>/include, a nie
# w jednym drzewie boost/ - to drzewo powstaje dopiero po `b2 headers`.
# Zamiast budowac b2 tylko po to, zeby przestawic symlinki, skladamy liste
# katalogow i oddajemy ja jako Boost::boost. Valhalla linkuje wylacznie ten
# target (src/CMakeLists.txt) i uzywa samych naglowkow, wiec to wystarcza.
#
# Modul dziala jako fallback po CONFIG (Valhalla ustawia
# CMAKE_FIND_PACKAGE_PREFER_CONFIG), czyli w praktyce zawsze - w NDK nie ma
# systemowego Boosta, ktory moglby sie tu wtracic.

set(_boost_root "${CMAKE_CURRENT_LIST_DIR}/../../third_party/boost")
get_filename_component(_boost_root "${_boost_root}" ABSOLUTE)

if(NOT EXISTS "${_boost_root}/libs")
  set(Boost_FOUND FALSE)
  if(Boost_FIND_REQUIRED)
    message(FATAL_ERROR "Brak submodulu Boosta. Uruchom: git submodule update --init --recursive")
  endif()
  return()
endif()

# Dwa poziomy zagniezdzenia, bo biblioteki zlozone (numeric, functional)
# trzymaja swoje czesci osobno: libs/numeric/conversion/include.
file(GLOB _boost_includes
  "${_boost_root}/libs/*/include"
  "${_boost_root}/libs/*/*/include")

if(NOT _boost_includes)
  set(Boost_FOUND FALSE)
  if(Boost_FIND_REQUIRED)
    message(FATAL_ERROR "Submodul Boosta jest pusty. Uruchom: git submodule update --init --recursive")
  endif()
  return()
endif()

set(Boost_INCLUDE_DIRS ${_boost_includes})
set(Boost_LIBRARIES "")
set(Boost_FOUND TRUE)

# Wersja czytana z naglowka, a nie wpisana tutaj: submodul przypina wersje
# i to on ma byc zrodlem prawdy takze dla warunku "1.71 albo nowszy".
file(STRINGS "${_boost_root}/libs/config/include/boost/version.hpp" _boost_version_line
  REGEX "#define BOOST_VERSION ")
string(REGEX MATCH "[0-9]+" _boost_version_number "${_boost_version_line}")
math(EXPR _boost_major "${_boost_version_number} / 100000")
math(EXPR _boost_minor "${_boost_version_number} / 100 % 1000")
math(EXPR _boost_patch "${_boost_version_number} % 100")
set(Boost_VERSION "${_boost_major}.${_boost_minor}.${_boost_patch}")
set(Boost_VERSION_STRING "${Boost_VERSION}")

if(NOT TARGET Boost::boost)
  add_library(Boost::boost INTERFACE IMPORTED)
  set_target_properties(Boost::boost PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES "${Boost_INCLUDE_DIRS}")
endif()
if(NOT TARGET Boost::headers)
  add_library(Boost::headers INTERFACE IMPORTED)
  set_target_properties(Boost::headers PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES "${Boost_INCLUDE_DIRS}")
endif()

include(FindPackageHandleStandardArgs)
find_package_handle_standard_args(Boost
  REQUIRED_VARS Boost_INCLUDE_DIRS
  VERSION_VAR Boost_VERSION)
