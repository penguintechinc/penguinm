cmake_minimum_required(VERSION 3.22.1)
project(gazer_uvc_tests LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()
if(POLICY CMP0169)
  cmake_policy(SET CMP0169 OLD)
endif()

option(GAZER_ENABLE_COVERAGE "Enable host code coverage instrumentation" OFF)
set(GAZER_COVERAGE_MODE "gcov" CACHE STRING "Coverage backend: gcov or llvm-cov")

include(ExternalProject)
include(FetchContent)

# ------------------------------------------------------------------------------
# Pinned third-party dependencies matching ../CMakeLists.txt + googletest v1.17.0
# ------------------------------------------------------------------------------
set(GAZER_LIBJPEG_TURBO_URL
    "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.1/libjpeg-turbo-3.2.1.tar.gz")
set(GAZER_LIBJPEG_TURBO_SHA256
    "c27ad72a68da151177929aa969ae773a2da5ac2af9ce946079314fdac8cece7f")

set(GAZER_LIBYUV_REPO "https://chromium.googlesource.com/libyuv/libyuv")
set(GAZER_LIBYUV_COMMIT "a149f27525784c9f820a2ff0a536a72cec24e73c")

set(GAZER_GOOGLETEST_URL
    "https://github.com/google/googletest/archive/refs/tags/v1.17.0.tar.gz")
set(GAZER_GOOGLETEST_SHA256
    "65fab701d9829d38cb77c14acdc431d2108bfdbf8979e40eb8ae567edf10b27c")

# ------------------------------------------------------------------------------
# 1. libjpeg-turbo (3.2.1) — static TurboJPEG 3 API via ExternalProject_Add
# ------------------------------------------------------------------------------
set(LIBJPEG_TURBO_PREFIX "${CMAKE_CURRENT_BINARY_DIR}/libjpeg_turbo_ep")
set(LIBJPEG_TURBO_INSTALL_DIR "${LIBJPEG_TURBO_PREFIX}/install")
set(LIBJPEG_TURBO_INCLUDE_DIR "${LIBJPEG_TURBO_INSTALL_DIR}/include")
set(LIBJPEG_TURBO_STATIC_LIB "${LIBJPEG_TURBO_INSTALL_DIR}/lib/libturbojpeg.a")
file(MAKE_DIRECTORY "${LIBJPEG_TURBO_INCLUDE_DIR}")

set(GAZER_JPEG_CMAKE_ARGS
  -DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON
  -DCMAKE_INSTALL_PREFIX=${LIBJPEG_TURBO_INSTALL_DIR}
  -DCMAKE_INSTALL_LIBDIR=lib
  -DCMAKE_INSTALL_INCLUDEDIR=include
  -DENABLE_SHARED=OFF
  -DENABLE_STATIC=ON
  -DWITH_TURBOJPEG=ON
  -DWITH_TOOLS=OFF
  -DWITH_TESTS=OFF
  -DWITH_SIMD=OFF
  -DREQUIRE_SIMD=OFF
)
if(CMAKE_MAKE_PROGRAM)
  list(APPEND GAZER_JPEG_CMAKE_ARGS -DCMAKE_MAKE_PROGRAM=${CMAKE_MAKE_PROGRAM})
endif()

ExternalProject_Add(libjpeg_turbo_ep
  PREFIX "${LIBJPEG_TURBO_PREFIX}"
  URL "${GAZER_LIBJPEG_TURBO_URL}"
  URL_HASH "SHA256=${GAZER_LIBJPEG_TURBO_SHA256}"
  CMAKE_GENERATOR "${CMAKE_GENERATOR}"
  CMAKE_ARGS ${GAZER_JPEG_CMAKE_ARGS}
  BUILD_BYPRODUCTS "${LIBJPEG_TURBO_STATIC_LIB}"
)

add_library(turbojpeg_static STATIC IMPORTED)
set_target_properties(turbojpeg_static PROPERTIES
  IMPORTED_LOCATION "${LIBJPEG_TURBO_STATIC_LIB}"
  INTERFACE_INCLUDE_DIRECTORIES "${LIBJPEG_TURBO_INCLUDE_DIR}"
)
add_dependencies(turbojpeg_static libjpeg_turbo_ep)

# ------------------------------------------------------------------------------
# 2. libyuv (Chromium official repo, exact 40-char commit SHA) — static only
# ------------------------------------------------------------------------------
set(LIBYUV_DISABLE_JPEG ON CACHE BOOL "" FORCE)
set(UNIT_TEST OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
  libyuv
  GIT_REPOSITORY "${GAZER_LIBYUV_REPO}"
  GIT_TAG "${GAZER_LIBYUV_COMMIT}"
)
FetchContent_GetProperties(libyuv)
if(NOT libyuv_POPULATED)
  FetchContent_Populate(libyuv)
  add_subdirectory(
    "${libyuv_SOURCE_DIR}"
    "${CMAKE_CURRENT_BINARY_DIR}/libyuv-build"
    EXCLUDE_FROM_ALL
  )
endif()

# ------------------------------------------------------------------------------
# 3. googletest (v1.17.0)
# ------------------------------------------------------------------------------
set(INSTALL_GTEST OFF CACHE BOOL "" FORCE)
set(BUILD_GMOCK OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
  googletest
  URL "${GAZER_GOOGLETEST_URL}"
  URL_HASH "SHA256=${GAZER_GOOGLETEST_SHA256}"
)
FetchContent_GetProperties(googletest)
if(NOT googletest_POPULATED)
  FetchContent_Populate(googletest)
  add_subdirectory(
    "${googletest_SOURCE_DIR}"
    "${CMAKE_CURRENT_BINARY_DIR}/googletest-build"
    EXCLUDE_FROM_ALL
  )
endif()

# ------------------------------------------------------------------------------
# 4. Pure C++ UVC helper library under test
# ------------------------------------------------------------------------------
set(GAZER_CPP_DIR "${CMAKE_CURRENT_SOURCE_DIR}/..")

add_library(gazer_uvc_core STATIC
  "${GAZER_CPP_DIR}/uvc_format_negotiator.cpp"
  "${GAZER_CPP_DIR}/uvc_frame_decoder.cpp"
)
target_include_directories(gazer_uvc_core
  PUBLIC
    "${GAZER_CPP_DIR}"
  PRIVATE
    "${libyuv_SOURCE_DIR}/include"
)
target_compile_options(gazer_uvc_core PRIVATE -Wall -Wextra)
target_link_libraries(gazer_uvc_core
  PUBLIC
    turbojpeg_static
    yuv
)

if(GAZER_ENABLE_COVERAGE)
  if(GAZER_COVERAGE_MODE STREQUAL "llvm-cov")
    target_compile_options(gazer_uvc_core PRIVATE -O0 -g -fprofile-instr-generate -fcoverage-mapping)
  else()
    target_compile_options(gazer_uvc_core PRIVATE -O0 -g --coverage)
  endif()
endif()

# ------------------------------------------------------------------------------
# 5. Googletest executable
# ------------------------------------------------------------------------------
enable_testing()

add_executable(gazer_uvc_unit_tests
  uvc_format_negotiator_test.cpp
  uvc_frame_decoder_test.cpp
)
target_include_directories(gazer_uvc_unit_tests
  PRIVATE
    "${GAZER_CPP_DIR}"
    "${LIBJPEG_TURBO_INCLUDE_DIR}"
)
target_compile_options(gazer_uvc_unit_tests PRIVATE -Wall -Wextra)
target_link_libraries(gazer_uvc_unit_tests
  PRIVATE
    gazer_uvc_core
    GTest::gtest_main
)

if(GAZER_ENABLE_COVERAGE)
  if(GAZER_COVERAGE_MODE STREQUAL "llvm-cov")
    target_link_options(gazer_uvc_unit_tests PRIVATE -fprofile-instr-generate -fcoverage-mapping)
  else()
    target_link_options(gazer_uvc_unit_tests PRIVATE --coverage)
  endif()
endif()

include(GoogleTest)
gtest_discover_tests(gazer_uvc_unit_tests)
