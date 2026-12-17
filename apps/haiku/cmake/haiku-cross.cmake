# Copied from exponentialcms-client-haiku (MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later).
# CMake toolchain file for the Haiku cross-compiler image (ghcr.io/haiku/cross-compiler:<arch>-r1beta5): its
# compiler is /bin/<arch>-unknown-haiku-g++ with the sysroot /tools/cross-tools-<arch>/sysroot, whose boot/system is
# the extracted haiku and haiku_devel packages. cmake -DCMAKE_TOOLCHAIN_FILE=cmake/haiku-cross.cmake [-DHAIKU_ARCH=x86_64]
set(CMAKE_SYSTEM_NAME Haiku)
if(NOT HAIKU_ARCH)
  set(HAIKU_ARCH x86_64)
endif()
set(CMAKE_SYSTEM_PROCESSOR ${HAIKU_ARCH})
set(CMAKE_SYSROOT /tools/cross-tools-${HAIKU_ARCH}/sysroot)
set(CMAKE_C_COMPILER ${HAIKU_ARCH}-unknown-haiku-gcc)
set(CMAKE_CXX_COMPILER ${HAIKU_ARCH}-unknown-haiku-g++)
set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT} ${CMAKE_SYSROOT}/boot/system ${CMAKE_SYSROOT}/boot/system/develop)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
