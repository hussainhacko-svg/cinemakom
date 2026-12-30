cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "crash_catcher.cc"
  "window_handle.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
# libgcc_s before the engine: Flutter 3.50's libflutter_linux_gtk.so exports
# LLVM libunwind's _Unwind_* (flutter#196402), and whichever library comes
# first in NEEDED answers every library's _Unwind_* calls. With the engine
# first, libmpv's LuaJIT mixes the two unwinders and crashes the app when
# one of mpv's Lua scripts raises an error (at a seek, a quality change),
# and a C++ plugin can't catch its own exceptions. Remove once a stable
# Flutter has flutter#196451 (`nm -D --defined-only` on the engine shows
# no _Unwind_).
target_link_libraries(${BINARY_NAME} PRIVATE
  "-Wl,--push-state,--no-as-needed" gcc_s "-Wl,--pop-state")
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

# Catches crashes (docs/CRASHES.md §6.10, third_party/README.md): Sentry's
# library, inside the app's process, with no network of its own.
target_link_libraries(${BINARY_NAME} PRIVATE sentry)
target_compile_features(${BINARY_NAME} PRIVATE cxx_std_17)
target_compile_definitions(${BINARY_NAME} PRIVATE
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
# --dart-define=CRASH_TEST=true, as Flutter hands it over (base64): only then
# can the app be told to crash (docs/CRASHES.md §7).
file(READ "${FLUTTER_MANAGED_DIR}/ephemeral/generated_config.cmake" flutter_config)
if(flutter_config MATCHES "Q1JBU0hfVEVTVD10cnVl")
  target_compile_definitions(${BINARY_NAME} PRIVATE CRASH_TEST)
endif()

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
