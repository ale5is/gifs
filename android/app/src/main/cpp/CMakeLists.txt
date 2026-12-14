cmake_minimum_required(VERSION 3.22.1)
project(onlinectr_duckstation_android C CXX)

option(ONLINECTR_LINK_DUCKSTATION_CORE "Try to link DuckStation common/util/core into the Android bridge" OFF)
set(DUCKSTATION_ROOT
  "${CMAKE_CURRENT_LIST_DIR}/../../../../../duckstation-gpl"
  CACHE PATH "DuckStation source root used by the embedded Android core")
set(ONLINECTR_ANDROID_DEPS_ROOT
  "${CMAKE_CURRENT_LIST_DIR}/../../../../../android-deps/prebuilt/android-arm64"
  CACHE PATH "DuckStation Android dependency install prefix")
get_filename_component(ONLINECTR_ANDROID_DEPS_ROOT "${ONLINECTR_ANDROID_DEPS_ROOT}" ABSOLUTE)

add_library(onlinectr_duckstation SHARED
  android_host.cpp
)

target_compile_features(onlinectr_duckstation PRIVATE cxx_std_20)
target_compile_options(onlinectr_duckstation PRIVATE
  -Wall
  -Wextra
  -Wno-unused-parameter
  -Wno-missing-field-initializers)

target_include_directories(onlinectr_duckstation PRIVATE
  "${DUCKSTATION_ROOT}/src"
  "${DUCKSTATION_ROOT}/android"
)

if(ONLINECTR_LINK_DUCKSTATION_CORE)
  set(CMAKE_CXX_STANDARD 20)
  set(CMAKE_CXX_STANDARD_REQUIRED ON)
  set(CMAKE_CXX_EXTENSIONS OFF)

  list(APPEND CMAKE_MODULE_PATH "${DUCKSTATION_ROOT}/CMakeModules")
  include(DuckStationUtils)
  detect_compiler()
  detect_architecture()
  detect_page_size()
  detect_cache_line_size()

  set(ENABLE_OPENGL ON CACHE BOOL "" FORCE)
  set(ENABLE_VULKAN ON CACHE BOOL "" FORCE)
  set(BUILD_REGTEST OFF CACHE BOOL "" FORCE)
  set(BUILD_TESTS OFF CACHE BOOL "" FORCE)
  set(THREADS_PREFER_PTHREAD_FLAG ON)

  if(DEFINED CMAKE_ANDROID_ARCH_ABI AND NOT CMAKE_ANDROID_ARCH_ABI STREQUAL "arm64-v8a")
    message(FATAL_ERROR "ONLINECTR_LINK_DUCKSTATION_CORE currently has Android dependencies only for arm64-v8a.")
  endif()
  list(PREPEND CMAKE_PREFIX_PATH "${ONLINECTR_ANDROID_DEPS_ROOT}")
  set(CMAKE_FIND_PACKAGE_PREFER_CONFIG ON)
  set(Freetype_DIR "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/freetype")
  set(ZLIB_DIR "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/ZLIB")

  find_package(Threads REQUIRED)
  find_package(ZLIB CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/ZLIB")
  find_package(zstd CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/zstd")
  find_package(WebP CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/share/WebP/cmake")
  find_package(PNG CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/PNG")
  find_package(libjpeg-turbo CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/libjpeg-turbo")
  find_package(freetype CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/freetype")
  find_package(harfbuzz CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/harfbuzz")
  find_package(plutosvg CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/plutosvg")
  find_package(cpuinfo CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/cpuinfo")
  find_package(SoundTouch CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/SoundTouch")
  find_package(libzip CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/libzip")
  find_package(Shaderc CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/lib/cmake/Shaderc")
  find_package(spirv_cross_c_shared CONFIG REQUIRED
    NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH PATHS "${ONLINECTR_ANDROID_DEPS_ROOT}/share/spirv_cross_c_shared/cmake")

  if(NOT TARGET Zstd::Zstd AND TARGET zstd::libzstd_shared)
    add_library(Zstd::Zstd INTERFACE IMPORTED)
    target_link_libraries(Zstd::Zstd INTERFACE zstd::libzstd_shared)
  endif()
  if(NOT TARGET JPEG::JPEG AND TARGET libjpeg-turbo::jpeg)
    add_library(JPEG::JPEG INTERFACE IMPORTED)
    target_link_libraries(JPEG::JPEG INTERFACE libjpeg-turbo::jpeg)
  endif()
  if(NOT TARGET WebP::libwebp AND TARGET WebP::webp)
    add_library(WebP::libwebp INTERFACE IMPORTED)
    target_link_libraries(WebP::libwebp INTERFACE WebP::webp)
  endif()
  if(NOT TARGET lunasvg::lunasvg)
    add_library(lunasvg::lunasvg INTERFACE IMPORTED)
  endif()

  foreach(target DiscordRPC::discord-rpc)
    if(NOT TARGET ${target})
      add_library(${target} INTERFACE IMPORTED)
    endif()
  endforeach()

  add_subdirectory("${DUCKSTATION_ROOT}/dep" "${CMAKE_CURRENT_BINARY_DIR}/duckstation-dep" EXCLUDE_FROM_ALL)
  add_subdirectory("${DUCKSTATION_ROOT}/src/common" "${CMAKE_CURRENT_BINARY_DIR}/duckstation-common" EXCLUDE_FROM_ALL)
  add_subdirectory("${DUCKSTATION_ROOT}/src/util" "${CMAKE_CURRENT_BINARY_DIR}/duckstation-util" EXCLUDE_FROM_ALL)
  add_subdirectory("${DUCKSTATION_ROOT}/src/core" "${CMAKE_CURRENT_BINARY_DIR}/duckstation-core" EXCLUDE_FROM_ALL)
  # System::Execute is compiled in the core target, so propagate the Android
  # guest-RAM lock integration define to that target as well as the bridge.
  target_compile_definitions(core PRIVATE ONLINECTR_DUCKSTATION_CORE_LINK=1)
  add_subdirectory("${DUCKSTATION_ROOT}/src/scmversion" "${CMAKE_CURRENT_BINARY_DIR}/duckstation-scmversion" EXCLUDE_FROM_ALL)
  target_include_directories(util PRIVATE "${DUCKSTATION_ROOT}/android")

  set(ONLINECTR_MODSDK_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../../../../external-src/CTR-ModSDK")
  add_library(onlinectr_enet STATIC
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/callbacks.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/compress.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/host.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/list.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/packet.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/peer.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/protocol.c"
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/unix.c"
  )
  target_compile_definitions(onlinectr_enet PRIVATE HAS_FCNTL=1 HAS_POLL=1 HAS_SOCKLEN_T=1)
  target_include_directories(onlinectr_enet PUBLIC "${ONLINECTR_MODSDK_ROOT}/externals/enet/include")

  target_sources(onlinectr_duckstation PRIVATE onlinectr_client_android.cpp)
  target_include_directories(onlinectr_duckstation PRIVATE
    "${ONLINECTR_MODSDK_ROOT}/externals/enet/include"
    "${ONLINECTR_MODSDK_ROOT}/decompile/General/AltMods/Gasmoxian")

  target_compile_definitions(onlinectr_duckstation PRIVATE ONLINECTR_DUCKSTATION_CORE_LINK=1)
  target_compile_definitions(onlinectr_duckstation PRIVATE ONLINECTR_DUCKSTATION_GPL=1)
  if(TARGET speex)
    target_sources(onlinectr_duckstation PRIVATE $<TARGET_OBJECTS:speex>)
  endif()
  target_link_libraries(onlinectr_duckstation PRIVATE core scmversion onlinectr_enet)
endif()

target_link_libraries(onlinectr_duckstation PRIVATE
  android
  aaudio
  log
  OpenSLES
)
