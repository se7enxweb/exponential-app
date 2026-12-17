# The Exponential App for Haiku (apps/haiku). Two builds from one tree:
#
#  - On a Linux (or any POSIX) host: the portable core (core/) and its unit tests (tests/), no Haiku needed.
#      cmake -S apps/haiku -B build-host && cmake --build build-host && ctest --test-dir build-host
#  - For Haiku, natively or with Haiku's cross-compiler (cmake/haiku-cross.cmake): the app itself, on the
#    Interface, Locale, Network, Storage and Translation Kits, with the generated client
#    exponentialcms-client-haiku (fetched as the v0.0.1 source archive and compiled in, or the installed
#    HaikuPorts package with -DEXP_SYSTEM_CLIENT=ON).
#
# SPDX-License-Identifier: GPL-2.0-or-later
cmake_minimum_required(VERSION 3.19)
file(STRINGS VERSION EXP_APP_VERSION LIMIT_COUNT 1)
project(exponential-app-haiku VERSION ${EXP_APP_VERSION} LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS ON)

get_filename_component(EXP_REPO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
set(EXP_APP_CONFIG "${EXP_REPO_DIR}/config/app.config.json" CACHE FILEPATH "White-label configuration (spec 14)")
set(EXP_BUILD_INFO "" CACHE FILEPATH "build_info.json written by tool/build_info.py (spec S2)")

add_library(expcore STATIC
  core/AppModel.cpp
  core/Auth.cpp
  core/Brand.cpp
  core/Config.cpp
  core/FieldCodec.cpp
  core/HttpCache.cpp
  core/JsonValue.cpp
  core/Loopback.cpp
  core/RichText.cpp
  core/Routes.cpp)
target_include_directories(expcore PUBLIC core)
target_compile_options(expcore PRIVATE -Wall -Wextra -Wno-unused-parameter)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "Haiku")
  # Host build: the core and its tests (spec 19: unit tests of everything that is not UI).
  enable_testing()
  find_package(Threads REQUIRED)
  add_executable(exp_core_tests tests/main.cpp tests/test_core.cpp tests/test_content.cpp)
  target_link_libraries(exp_core_tests PRIVATE expcore Threads::Threads)
  target_compile_definitions(exp_core_tests PRIVATE EXP_REPO_DIR="${EXP_REPO_DIR}")
  foreach(suite json config auth routes brand fieldcodec richtext cache about model)
    add_test(NAME ${suite} COMMAND exp_core_tests ${suite})
  endforeach()
  return()
endif()

# --- Haiku ---------------------------------------------------------------------------------------------------

set(HAIKU_DEVELOP "${CMAKE_SYSROOT}/boot/system/develop" CACHE PATH "Haiku develop directory")
set(HAIKU_LIB_DIR "${HAIKU_DEVELOP}/lib" CACHE PATH "Haiku develop/lib directory of the target architecture")
option(EXP_SYSTEM_CLIENT "Use the installed exponentialcms_client package instead of the v0.0.1 sources" OFF)
set(EXP_SIGNATURE_LEAF "" CACHE STRING "Catalog folder name (the signature without application/)")

foreach(lib netservices2 netservices shared localestub)
  find_library(HAIKU_LIB_${lib} NAMES lib${lib}.a PATHS "${HAIKU_LIB_DIR}" NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH)
  if(NOT HAIKU_LIB_${lib})
    message(FATAL_ERROR "lib${lib}.a is not in ${HAIKU_LIB_DIR} (install haiku_devel)")
  endif()
endforeach()

if(EXP_SYSTEM_CLIENT)
  find_library(EXP_CLIENT_LIBRARY exponentialcms_client REQUIRED)
  find_path(EXP_CLIENT_INCLUDE ExpClient.h PATH_SUFFIXES exponential REQUIRED)
  set(EXP_CLIENT_SOURCES "")
else()
  include(FetchContent)
  FetchContent_Declare(expclient
    URL https://github.com/se7enxweb/exponentialcms-client-haiku/archive/v0.0.1.tar.gz
    URL_HASH SHA256=f803d275e23dcb86bd9c12b549f06819e22331b8137a0a30f18d2c5f345728a4)
  FetchContent_GetProperties(expclient)
  if(NOT expclient_POPULATED)
    FetchContent_Populate(expclient)
  endif()
  set(EXP_CLIENT_INCLUDE "${expclient_SOURCE_DIR}/src")
  set(EXP_CLIENT_SOURCES "${expclient_SOURCE_DIR}/src/ExpClient.cpp" "${expclient_SOURCE_DIR}/src/ExpModels.cpp")
endif()

# Built into the app: the configuration, the shared GraphQL documents, the license and the build information.
file(READ "${EXP_APP_CONFIG}" EXP_CONFIG_TEXT)
set(EXP_GRAPHQL_TEXT "")
file(GLOB EXP_GRAPHQL_FILES "${EXP_REPO_DIR}/contract/graphql/*.graphql")
list(SORT EXP_GRAPHQL_FILES)
foreach(document ${EXP_GRAPHQL_FILES})
  file(READ "${document}" text)
  string(APPEND EXP_GRAPHQL_TEXT "${text}\n")
endforeach()
file(READ "${EXP_REPO_DIR}/LICENSE" EXP_LICENSE_TEXT)

set(EXP_BI_VERSION "${EXP_APP_VERSION}")
string(REGEX MATCH "^[0-9]+\\.[0-9]+" EXP_BI_LINE "${EXP_APP_VERSION}")
set(EXP_BI_BRANCH "")
set(EXP_BI_COMMIT "")
set(EXP_BI_TAG "")
string(TIMESTAMP EXP_BI_BUILD_DATE "%Y-%m-%dT%H:%M:%SZ" UTC)
string(TIMESTAMP EXP_BI_RELEASED "%Y-%m-%d" UTC)
set(EXP_BI_CONTRIBUTORS "\"7x\"")
if(EXP_BUILD_INFO AND EXISTS "${EXP_BUILD_INFO}")
  file(READ "${EXP_BUILD_INFO}" info)
  foreach(key version line branch commit tag released buildDate)
    string(JSON value ERROR_VARIABLE missing GET "${info}" ${key})
    if(missing OR value STREQUAL "null" OR value STREQUAL "NOTFOUND")
      set(value "")
    endif()
    string(TOUPPER "${key}" upper)
    if(upper STREQUAL "BUILDDATE")
      set(upper "BUILD_DATE")
    endif()
    set(EXP_BI_${upper} "${value}")
  endforeach()
  string(JSON count LENGTH "${info}" contributors)
  set(EXP_BI_CONTRIBUTORS "")
  if(count GREATER 0)
    math(EXPR last "${count} - 1")
    foreach(i RANGE ${last})
      string(JSON name GET "${info}" contributors ${i})
      string(REPLACE "\"" "" name "${name}")
      list(APPEND names "\"${name}\"")
    endforeach()
    string(JOIN ", " EXP_BI_CONTRIBUTORS ${names})
  endif()
endif()

file(READ "${CMAKE_CURRENT_SOURCE_DIR}/src/Generated.cpp.in" generated)
foreach(name EXP_CONFIG_TEXT EXP_GRAPHQL_TEXT EXP_LICENSE_TEXT EXP_BI_VERSION EXP_BI_LINE EXP_BI_BRANCH
    EXP_BI_COMMIT EXP_BI_TAG EXP_BI_RELEASED EXP_BI_BUILD_DATE EXP_BI_CONTRIBUTORS)
  string(REPLACE "@${name}@" "${${name}}" generated "${generated}")
endforeach()
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/Generated.cpp.new" "${generated}")
configure_file("${CMAKE_CURRENT_BINARY_DIR}/Generated.cpp.new" "${CMAKE_CURRENT_BINARY_DIR}/Generated.cpp" COPYONLY)

set(EXP_APP_SOURCES
  src/AdminView.cpp
  src/App.cpp
  src/Backend.cpp
  src/ContentView.cpp
  src/EditorView.cpp
  src/ExpAboutWindow.cpp
  src/ImageWindow.cpp
  src/Lists.cpp
  src/MainWindow.cpp
  src/SettingsWindow.cpp
  src/Strings.cpp
  src/Ui.cpp)

add_executable(Exponential ${EXP_APP_SOURCES} "${CMAKE_CURRENT_BINARY_DIR}/Generated.cpp" ${EXP_CLIENT_SOURCES})
# Haiku loads an application like a shared object: its code is position independent (-fPIC, not -fPIE).
target_compile_options(Exponential PRIVATE -fPIC -Wall -Wno-multichar -Wno-unused-parameter)
target_include_directories(Exponential PRIVATE src "${EXP_CLIENT_INCLUDE}"
  "${HAIKU_DEVELOP}/headers/private/netservices2" "${HAIKU_DEVELOP}/headers/private/shared"
  "${HAIKU_DEVELOP}/headers/private/support")
target_link_libraries(Exponential PRIVATE expcore
  ${HAIKU_LIB_localestub} ${HAIKU_LIB_netservices2} ${HAIKU_LIB_netservices} ${HAIKU_LIB_shared}
  be bnetapi network translation tracker)
if(EXP_SYSTEM_CLIENT)
  target_link_libraries(Exponential PRIVATE ${EXP_CLIENT_LIBRARY})
endif()
set_property(TARGET expcore PROPERTY POSITION_INDEPENDENT_CODE ON)

# The app's sources preprocessed with B_COLLECTING_CATKEYS, for collectcatkeys (Locale Kit catalogs). Like the
# makefile-engine: all sources in one stream, so each file's B_TRANSLATION_CONTEXT applies to its strings.
set(EXP_CATKEYS_SOURCES "")
foreach(source ${EXP_APP_SOURCES})
  list(APPEND EXP_CATKEYS_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/${source}")
endforeach()
string(JOIN "|" EXP_CATKEYS_SOURCE_LIST ${EXP_CATKEYS_SOURCES})
add_custom_command(OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/Exponential.pre"
  COMMAND ${CMAKE_COMMAND} -DCXX=${CMAKE_CXX_COMPILER}
    "-DINCLUDES=$<JOIN:$<TARGET_PROPERTY:Exponential,INCLUDE_DIRECTORIES>,|>|${CMAKE_CURRENT_SOURCE_DIR}/core"
    "-DSOURCES=${EXP_CATKEYS_SOURCE_LIST}" -DOUTPUT=${CMAKE_CURRENT_BINARY_DIR}/Exponential.pre
    -P "${CMAKE_CURRENT_SOURCE_DIR}/tool/catkeys_source.cmake"
  DEPENDS ${EXP_CATKEYS_SOURCES} "${CMAKE_CURRENT_SOURCE_DIR}/tool/catkeys_source.cmake"
  VERBATIM)
add_custom_target(catkeys-source ALL DEPENDS "${CMAKE_CURRENT_BINARY_DIR}/Exponential.pre")
