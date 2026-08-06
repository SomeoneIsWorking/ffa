cmake_minimum_required(VERSION 3.24)
project(ffa VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
endif()

include(FetchContent)

# ── lucent: the single diagnostics logger ───────────────────────────────────────────────────────
# The env-var names are fixed at BUILD time so a line logged before main still reads the right
# variable. Users type FFA_LUCENT_DEBUG=cpu,ppu,extract,render — never a bare printf.
set(LUCENT_CHANNEL_ENV  "FFA_LUCENT_DEBUG"    CACHE STRING "" FORCE)
set(LUCENT_LOG_FILE_ENV "FFA_LUCENT_LOG_FILE" CACHE STRING "" FORCE)
FetchContent_Declare(lucent
    GIT_REPOSITORY https://github.com/SomeoneIsWorking/lucent.git
    GIT_TAG        main
)
FetchContent_MakeAvailable(lucent)

find_package(SDL3 REQUIRED CONFIG)

# ── core: ROM provisioning, config, paths ───────────────────────────────────────────────────────
add_library(ffa_core STATIC
    src/core/sha1.cpp
    src/core/ips.cpp
    src/core/rom_source.cpp
)
target_include_directories(ffa_core PUBLIC src)
target_link_libraries(ffa_core PUBLIC lucent::lucent)

add_executable(ffa src/main.cpp)
target_link_libraries(ffa PRIVATE ffa_core SDL3::SDL3)

# ── tests ───────────────────────────────────────────────────────────────────────────────────────
enable_testing()
add_executable(ffa_core_tests tests/core_tests.cpp)
target_link_libraries(ffa_core_tests PRIVATE ffa_core)
add_test(NAME core COMMAND ffa_core_tests)
