cmake_minimum_required(VERSION 3.13)
project(cactus_jni LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(cactus_jni SHARED cactus_jni.cpp)
find_library(log_lib log)
find_library(android_lib android)
find_library(dl_lib dl)

# Cactus 4.1.0 Android ARM64 static runtime. The setup script downloads the
# pinned archive; keeping the stub build allows typed/manual app features to
# build before the optional speech engine is installed.
set(CACTUS_DIR ${CMAKE_CURRENT_SOURCE_DIR}/cactus)
if(ANDROID_ABI STREQUAL "arm64-v8a"
   AND EXISTS "${CACTUS_DIR}/libcactus.a"
   AND EXISTS "${CACTUS_DIR}/cactus.h")
  add_library(cactus STATIC IMPORTED)
  set_target_properties(cactus PROPERTIES
      IMPORTED_LOCATION "${CACTUS_DIR}/libcactus.a")
  target_include_directories(cactus_jni PRIVATE "${CACTUS_DIR}")
  target_compile_definitions(cactus_jni PRIVATE CACTUS_REAL=1)
  target_link_libraries(cactus_jni PRIVATE cactus m ${dl_lib} ${log_lib} ${android_lib})
  message(STATUS "CACTUS: linking Cactus 4.1.0 Android ARM64 runtime")
else()
  message(WARNING "CACTUS: libcactus.a / cactus.h missing for ${ANDROID_ABI}; building voice-engine stub")
  target_link_libraries(cactus_jni PRIVATE ${log_lib} ${android_lib})
endif()

# Android 15+ devices may use 16 KB memory pages.
target_link_options(cactus_jni PRIVATE -Wl,-z,max-page-size=16384)
