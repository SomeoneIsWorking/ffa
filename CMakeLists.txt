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
find_package(Python3 REQUIRED COMPONENTS Interpreter)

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

# ── shaders: GLSL -> SPIR-V, embedded so the binary needs no data files ────────────────────────
find_program(GLSLC_EXE glslc)
if(NOT GLSLC_EXE)
    message(FATAL_ERROR "glslc not found — needed to compile the diorama shaders to SPIR-V")
endif()
set(SHADER_DIR ${CMAKE_BINARY_DIR}/generated)
file(MAKE_DIRECTORY ${SHADER_DIR})
set(SHADER_HEADERS)
foreach(pair "diorama.vert:vertex:kDioramaVertSpv:diorama_vert.h"
             "diorama.frag:fragment:kDioramaFragSpv:diorama_frag.h"
             "sprite.vert:vertex:kSpriteVertSpv:sprite_vert.h"
             "sprite.frag:fragment:kSpriteFragSpv:sprite_frag.h"
             "model.vert:vertex:kModelVertSpv:model_vert.h"
             "model.frag:fragment:kModelFragSpv:model_frag.h"
             "post.vert:vertex:kPostVertSpv:post_vert.h"
             "post.frag:fragment:kPostFragSpv:post_frag.h")
    string(REPLACE ":" ";" parts ${pair})
    list(GET parts 0 src)
    list(GET parts 1 stage)
    list(GET parts 2 sym)
    list(GET parts 3 hdr)
    add_custom_command(
        OUTPUT ${SHADER_DIR}/${hdr}
        COMMAND ${GLSLC_EXE} -fshader-stage=${stage}
                ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shaders/${src} -o ${SHADER_DIR}/${src}.spv
        COMMAND ${CMAKE_COMMAND} -DIN=${SHADER_DIR}/${src}.spv -DOUT=${SHADER_DIR}/${hdr}
                -DSYMBOL=${sym} -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
        DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shaders/${src}
                ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
        COMMENT "Compiling ${src} to SPIR-V"
        VERBATIM)
    list(APPEND SHADER_HEADERS ${SHADER_DIR}/${hdr})
endforeach()
add_custom_target(shaders DEPENDS ${SHADER_HEADERS})

# ── world + render: the diorama ────────────────────────────────────────────────────────────────
add_library(ffa_world STATIC
    src/world/vox_model.cpp
    src/world/rom_data.cpp
    src/world/collision.cpp
    src/world/diorama_mesh.cpp
    src/world/metatile_shapes.cpp
)
target_include_directories(ffa_world PUBLIC src)
target_link_libraries(ffa_world PUBLIC ffa_core)

add_library(ffa_render STATIC
    src/render/diorama.cpp
    src/render/camera_rig.cpp
)
target_include_directories(ffa_render PUBLIC src ${SHADER_DIR})
# ffa_game for the camera rig: it turns the game's own facing byte into a camera yaw, and reading
# that meaning from the state view is better than a second copy of the bit values living in here.
target_link_libraries(ffa_render PUBLIC ffa_world ffa_game SDL3::SDL3)
add_dependencies(ffa_render shaders)

# ── probe: does the port's reimplementation agree with the running game? ─────────────────
add_library(ffa_probe STATIC
    src/probe/collision_check.cpp
    src/probe/trace_points.cpp
    src/probe/room_harvest.cpp
    src/probe/session_checks.cpp
    src/probe/explorer.cpp
)
target_include_directories(ffa_probe PUBLIC src)
target_link_libraries(ffa_probe PUBLIC ffa_world ffa_game ffa_gb)

# ── hooks: ROM routines reimplemented natively, chosen per routine at run time ──────────────────
add_library(ffa_hooks STATIC src/hooks/overrides.cpp)
target_include_directories(ffa_hooks PUBLIC src)
target_link_libraries(ffa_hooks PUBLIC ffa_gb)

# ── app: the interactive shell ─────────────────────────────────────────────────────────────────
add_library(ffa_app STATIC
    src/app/input_log.cpp
    src/app/window.cpp
    src/app/scene_assets.cpp
)
target_include_directories(ffa_app PUBLIC src)
target_link_libraries(ffa_app PUBLIC ffa_game ffa_render SDL3::SDL3)

add_executable(ffa src/main.cpp)
target_link_libraries(ffa PRIVATE ffa_app ffa_hooks ffa_probe)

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

add_executable(ffa_world_tests tests/world_tests.cpp)
target_link_libraries(ffa_world_tests PRIVATE ffa_world)
add_test(NAME world COMMAND ffa_world_tests)

add_executable(ffa_hooks_tests tests/hooks_tests.cpp)
target_link_libraries(ffa_hooks_tests PRIVATE ffa_hooks)
add_test(NAME hooks COMMAND ffa_hooks_tests)

add_executable(ffa_render_tests tests/render_tests.cpp)
target_link_libraries(ffa_render_tests PRIVATE ffa_render)
add_test(NAME render COMMAND ffa_render_tests)

add_executable(ffa_app_tests tests/app_tests.cpp)
target_link_libraries(ffa_app_tests PRIVATE ffa_app)
add_test(NAME app COMMAND ffa_app_tests)

# .vox is generated from a reviewable text plan.  Keep the committed binary from drifting after a
# sculpt is edited; the weaver's --check path refuses a missing or non-identical output.
file(GLOB VOXEL_PLANS CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/data/diorama/voxels/src/*.vxt")
add_test(NAME woven_models
         COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/vox/weave.py --check
                 ${VOXEL_PLANS})
