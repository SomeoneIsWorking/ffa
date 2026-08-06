cmake_minimum_required(VERSION 3.24)
project(ffa VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
endif()

include(FetchContent)
include(cmake/SameBoy.cmake)

# ── lucent: the single diagnostics logger ───────────────────────────────────────────────────────
# The env-var names are fixed at BUILD time so a line logged before main still reads the right
# variable. Users type FFA_LUCENT_DEBUG=gb,extract,render — never a bare printf.
set(LUCENT_CHANNEL_ENV  "FFA_LUCENT_DEBUG"    CACHE STRING "" FORCE)
set(LUCENT_LOG_FILE_ENV "FFA_LUCENT_LOG_FILE" CACHE STRING "" FORCE)
FetchContent_Declare(lucent
    GIT_REPOSITORY https://github.com/SomeoneIsWorking/lucent.git
    GIT_TAG        main
)
FetchContent_MakeAvailable(lucent)

find_package(SDL3 REQUIRED CONFIG)

# ── core: ROM provisioning, hashing, patching ───────────────────────────────────────────────────
add_library(ffa_core STATIC
    src/core/sha1.cpp
    src/core/ips.cpp
    src/core/rom_source.cpp
    src/core/png.cpp
)
target_include_directories(ffa_core PUBLIC src)
target_link_libraries(ffa_core PUBLIC lucent::lucent)

# ── gb: the guest machine and its symbol table ──────────────────────────────────────────────────
add_library(ffa_gb STATIC
    src/gb/machine.cpp
    src/gb/symbols.cpp
)
target_include_directories(ffa_gb PUBLIC src ${CMAKE_BINARY_DIR}/generated)
target_link_libraries(ffa_gb PUBLIC ffa_core sameboy_core)
add_dependencies(ffa_gb bootrom)

# ── game: the native view of live state ────────────────────────────────────────────────────────
add_library(ffa_game STATIC
    src/game/state.cpp
)
target_include_directories(ffa_game PUBLIC src)
target_link_libraries(ffa_game PUBLIC ffa_gb)

# ── app: the interactive shell ─────────────────────────────────────────────────────────────────
add_library(ffa_app STATIC
    src/app/input_log.cpp
    src/app/window.cpp
)
target_include_directories(ffa_app PUBLIC src)
target_link_libraries(ffa_app PUBLIC ffa_game SDL3::SDL3)

add_executable(ffa src/main.cpp)
target_link_libraries(ffa PRIVATE ffa_app)

# ── tests ───────────────────────────────────────────────────────────────────────────────────────
enable_testing()
add_executable(ffa_core_tests tests/core_tests.cpp)
target_link_libraries(ffa_core_tests PRIVATE ffa_core)
add_test(NAME core COMMAND ffa_core_tests)

add_executable(ffa_gb_tests tests/gb_tests.cpp)
target_link_libraries(ffa_gb_tests PRIVATE ffa_gb)
add_test(NAME gb COMMAND ffa_gb_tests)

add_executable(ffa_game_tests tests/game_tests.cpp)
target_link_libraries(ffa_game_tests PRIVATE ffa_game)
add_test(NAME game COMMAND ffa_game_tests)

add_executable(ffa_app_tests tests/app_tests.cpp)
target_link_libraries(ffa_app_tests PRIVATE ffa_app)
add_test(NAME app COMMAND ffa_app_tests)
