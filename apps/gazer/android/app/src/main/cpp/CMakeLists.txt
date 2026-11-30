cmake_minimum_required(VERSION 3.22.1)
project(gazer_uvc LANGUAGES C CXX)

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

include(ExternalProject)
include(FetchContent)

# ------------------------------------------------------------------------------
# Supply-chain pinned third-party libraries (zero PRC-origin dependencies).
# Every tarball pin is verified by exact SHA256; libyuv uses an exact 40-char
# commit SHA from Chromium's official googlesource repository (whose archive
# tarballs have non-deterministic mtime).
# ------------------------------------------------------------------------------
set(GAZER_LIBUSB_URL
    "https://github.com/libusb/libusb/releases/download/v1.0.30/libusb-1.0.30.tar.bz2")
set(GAZER_LIBUSB_SHA256
    "fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf")

set(GAZER_LIBUVC_COMMIT "d2b41e451b13206c108a38c5966b78fb718528f9")
set(GAZER_LIBUVC_URL
    "https://github.com/libuvc/libuvc/archive/${GAZER_LIBUVC_COMMIT}.tar.gz")
set(GAZER_LIBUVC_SHA256
    "5dc168c93a6cd52534816353afdcb47df60512d6aeea49bdeb4ec0f48141abc7")

set(GAZER_LIBJPEG_TURBO_URL
    "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.1/libjpeg-turbo-3.2.1.tar.gz")
set(GAZER_LIBJPEG_TURBO_SHA256
    "c27ad72a68da151177929aa969ae773a2da5ac2af9ce946079314fdac8cece7f")

set(GAZER_LIBYUV_REPO "https://chromium.googlesource.com/libyuv/libyuv")
set(GAZER_LIBYUV_COMMIT "a149f27525784c9f820a2ff0a536a72cec24e73c")

# ------------------------------------------------------------------------------
# 1. libusb (v1.0.30) — static build using upstream Android config.h & sources
# ------------------------------------------------------------------------------
FetchContent_Declare(
  libusb
  URL "${GAZER_LIBUSB_URL}"
  URL_HASH "SHA256=${GAZER_LIBUSB_SHA256}"
)
FetchContent_GetProperties(libusb)
if(NOT libusb_POPULATED)
  FetchContent_Populate(libusb)
endif()

add_library(usb1_static STATIC
  "${libusb_SOURCE_DIR}/libusb/core.c"
  "${libusb_SOURCE_DIR}/libusb/descriptor.c"
  "${libusb_SOURCE_DIR}/libusb/hotplug.c"
  "${libusb_SOURCE_DIR}/libusb/io.c"
  "${libusb_SOURCE_DIR}/libusb/sync.c"
  "${libusb_SOURCE_DIR}/libusb/strerror.c"
  "${libusb_SOURCE_DIR}/libusb/os/linux_usbfs.c"
  "${libusb_SOURCE_DIR}/libusb/os/events_posix.c"
  "${libusb_SOURCE_DIR}/libusb/os/threads_posix.c"
  "${libusb_SOURCE_DIR}/libusb/os/linux_netlink.c"
)
target_include_directories(usb1_static
  PUBLIC
    "${libusb_SOURCE_DIR}/libusb"
  PRIVATE
    "${libusb_SOURCE_DIR}/android"
    "${libusb_SOURCE_DIR}/libusb/os"
)
target_compile_options(usb1_static PRIVATE -fvisibility=hidden -pthread)
target_link_libraries(usb1_static PRIVATE log)

# ------------------------------------------------------------------------------
# 2. libuvc (commit d2b41e451b13206c108a38c5966b78fb718528f9) — static, DISABLE_JPEG=ON
# ------------------------------------------------------------------------------
FetchContent_Declare(
  libuvc
  URL "${GAZER_LIBUVC_URL}"
  URL_HASH "SHA256=${GAZER_LIBUVC_SHA256}"
)
FetchContent_GetProperties(libuvc)
if(NOT libuvc_POPULATED)
  FetchContent_Populate(libuvc)
endif()

set(libuvc_VERSION_MAJOR 0)
set(libuvc_VERSION_MINOR 0)
set(libuvc_VERSION_PATCH 7)
set(libuvc_VERSION "0.0.7")
set(LIBUVC_HAS_JPEG OFF)
configure_file(
  "${libuvc_SOURCE_DIR}/include/libuvc/libuvc_config.h.in"
  "${CMAKE_CURRENT_BINARY_DIR}/generated/include/libuvc/libuvc_config.h"
  @ONLY
)

add_library(uvc_static STATIC
  "${libuvc_SOURCE_DIR}/src/ctrl.c"
  "${libuvc_SOURCE_DIR}/src/ctrl-gen.c"
  "${libuvc_SOURCE_DIR}/src/device.c"
  "${libuvc_SOURCE_DIR}/src/diag.c"
  "${libuvc_SOURCE_DIR}/src/frame.c"
  "${libuvc_SOURCE_DIR}/src/init.c"
  "${libuvc_SOURCE_DIR}/src/stream.c"
  "${libuvc_SOURCE_DIR}/src/misc.c"
)
target_include_directories(uvc_static
  PUBLIC
    "${libuvc_SOURCE_DIR}/include"
    "${CMAKE_CURRENT_BINARY_DIR}/generated/include"
)
target_compile_definitions(uvc_static PUBLIC LIBUVC_NUM_TRANSFER_BUFS=16)
target_compile_options(uvc_static PRIVATE -fvisibility=hidden -pthread)
target_link_libraries(uvc_static PUBLIC usb1_static)

# ------------------------------------------------------------------------------
# 3. libjpeg-turbo (3.2.1) — static TurboJPEG 3 API via ExternalProject_Add
#    (libjpeg-turbo forbids add_subdirectory() integration).
#    Disable x86 NASM SIMD on x86_64/x86 (host/CI runners may omit nasm/yasm);
#    keep ARM NEON SIMD enabled on arm64-v8a and armeabi-v7a.
# ------------------------------------------------------------------------------
set(GAZER_JPEG_WITH_SIMD ON)
if(CMAKE_ANDROID_ARCH_ABI STREQUAL "x86_64" OR CMAKE_ANDROID_ARCH_ABI STREQUAL "x86")
  set(GAZER_JPEG_WITH_SIMD OFF)
endif()

set(LIBJPEG_TURBO_PREFIX "${CMAKE_CURRENT_BINARY_DIR}/libjpeg_turbo_ep")
set(LIBJPEG_TURBO_INSTALL_DIR "${LIBJPEG_TURBO_PREFIX}/install")
set(LIBJPEG_TURBO_INCLUDE_DIR "${LIBJPEG_TURBO_INSTALL_DIR}/include")
set(LIBJPEG_TURBO_STATIC_LIB "${LIBJPEG_TURBO_INSTALL_DIR}/lib/libturbojpeg.a")
file(MAKE_DIRECTORY "${LIBJPEG_TURBO_INCLUDE_DIR}")

set(GAZER_JPEG_CMAKE_ARGS
  -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
  -DANDROID_ABI=${ANDROID_ABI}
  -DANDROID_PLATFORM=${ANDROID_PLATFORM}
  -DANDROID_STL=${ANDROID_STL}
  -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=${ANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES}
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
  -DWITH_SIMD=${GAZER_JPEG_WITH_SIMD}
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
# 4. libyuv (official Chromium source, exact 40-char commit SHA) — static only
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
# 5. gazer_uvc shared library (libgazer_uvc.so) — 16KB ELF LOAD alignment
# ------------------------------------------------------------------------------
add_library(gazer_uvc SHARED
  uvc_format_negotiator.cpp
  uvc_frame_decoder.cpp
  libuvc_bridge.cpp
)
target_include_directories(gazer_uvc
  PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${libyuv_SOURCE_DIR}/include"
)
target_compile_options(gazer_uvc PRIVATE -Wall -Wextra -fvisibility=hidden)
target_link_libraries(gazer_uvc
  PRIVATE
    uvc_static
    usb1_static
    turbojpeg_static
    yuv
    android
    log
)
target_link_options(gazer_uvc
  PRIVATE
    -Wl,-z,max-page-size=16384
    -Wl,--exclude-libs,ALL
)
