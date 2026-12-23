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
set(FETCHCONTENT_UPDATES_DISCONNECTED ON)
include(cmake/SameBoy.cmake)

# ── lucent: the single diagnostics logger ───────────────────────────────────────────────────────
# The env-var names are fixed at BUILD time so a line logged before main still reads the right
# variable. Users type FFA_LUCENT_DEBUG=gb,extract,render — never a bare printf.
set(LUCENT_CHANNEL_ENV "FFA_LUCENT_DEBUG" CACHE STRING "" FORCE)
set(LUCENT_LOG_FILE_ENV "FFA_LUCENT_LOG_FILE" CACHE STRING "" FORCE)
FetchContent_Declare(lucent
    GIT_REPOSITORY https://github.com/SomeoneIsWorking/lucent.git
    GIT_TAG main
)
FetchContent_MakeAvailable(lucent)

# ── RmlUi: live controls over the shipping SDL window ─────────────────────────────────────────
set(RMLUI_SAMPLES OFF CACHE BOOL "" FORCE)
set(RMLUI_LUA_BINDINGS OFF CACHE BOOL "" FORCE)
set(RMLUI_SVG_PLUGIN OFF CACHE BOOL "" FORCE)
set(RMLUI_LOTTIE_PLUGIN OFF CACHE BOOL "" FORCE)
FetchContent_Declare(rmlui
    GIT_REPOSITORY https://github.com/mikke89/RmlUi.git
    GIT_TAG 6.2
    GIT_SHALLOW TRUE
)
FetchContent_MakeAvailable(rmlui)

find_package(SDL3 REQUIRED CONFIG)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
find_program(CLANG_FORMAT_EXE clang-format REQUIRED)
find_program(CLANG_TIDY_EXE clang-tidy REQUIRED)

# ── core: ROM provisioning, hashing, patching ───────────────────────────────────────────────────
add_library(ffa_core STATIC
    src/core/dmg_palette.cpp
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
add_library(ffa_game STATIC src/game/state.cpp)
target_include_directories(ffa_game PUBLIC src)
target_link_libraries(ffa_game PUBLIC ffa_gb)

# Standalone remake state. The embedded guest is its oracle, not a transitive runtime dependency.
add_library(ffa_native_game STATIC
    src/game/native_simulation.cpp
    src/game/native_combat.cpp
    src/game/native_attack.cpp
)
target_include_directories(ffa_native_game PUBLIC src)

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
             "shadow.vert:vertex:kShadowVertSpv:shadow_vert.h"
             "shadow.frag:fragment:kShadowFragSpv:shadow_frag.h"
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
                -I ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shaders
                ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shaders/${src} -o ${SHADER_DIR}/${src}.spv
        COMMAND ${CMAKE_COMMAND} -DIN=${SHADER_DIR}/${src}.spv -DOUT=${SHADER_DIR}/${hdr}
                -DSYMBOL=${sym} -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
        DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shaders/${src}
                ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shaders/shadow_sample.glsl
                ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
        COMMENT "Compiling ${src} to SPIR-V"
        VERBATIM)
    list(APPEND SHADER_HEADERS ${SHADER_DIR}/${hdr})
endforeach()
add_custom_target(shaders DEPENDS ${SHADER_HEADERS})

# ── world + render: the diorama ────────────────────────────────────────────────────────────────
add_library(ffa_world STATIC
    src/world/aom_world_geometry.cpp
    src/world/aom_world_render_mesh.cpp
    src/world/authored_world_geometry.cpp
    src/world/actor_terrain.cpp
    src/world/cliff_height_calibration.cpp
    src/world/cliff_embedding.cpp
    src/world/outdoor_terrain.cpp
    src/world/vox_model.cpp
    src/world/rom_data.cpp
    src/world/collision.cpp
    src/world/diorama_mesh.cpp
    src/world/metatile_shapes.cpp
    src/world/room_prop_geometry.cpp
    src/world/room_scene_geometry.cpp
    src/world/room_scenes.cpp
    src/world/room_patterns.cpp
    src/world/terrain_facade_geometry.cpp
    src/world/terrain_layout.cpp
    src/world/terrain_layout_library.cpp
    src/world/terrain_layout_runtime.cpp
    src/world/terrain_map_topology.cpp
    src/world/terrain_polygon.cpp
    src/world/terrain_support_geometry.cpp
    src/world/terrain_wall_geometry.cpp
    src/world/voxel_surface_mesh.cpp
)
target_include_directories(ffa_world PUBLIC src)
target_link_libraries(ffa_world PUBLIC ffa_core)

# Native remake composition that joins FFA rules to imported AoM world queries. It stays separate
# from both the embedded guest app and the GPU renderer.
add_library(ffa_native_session STATIC
    src/app/native_game_session.cpp
    src/app/native_world_navigation.cpp
)
target_include_directories(ffa_native_session PUBLIC src)
target_link_libraries(ffa_native_session PUBLIC ffa_native_game ffa_world)

add_library(ffa_render STATIC
    src/render/camera_view.cpp
    src/render/diorama.cpp
    src/render/diorama_terrain_updates.cpp
    src/render/gpu_readback.cpp
    src/render/camera_rig.cpp
    src/render/lighting.cpp
    src/render/projection.cpp
    src/render/shadow_map.cpp
    src/render/sprite_gpu_cache.cpp
    src/render/terrain_texture_upload.cpp
)
target_include_directories(ffa_render PUBLIC src ${SHADER_DIR})
target_link_libraries(ffa_render PUBLIC ffa_world SDL3::SDL3)
add_dependencies(ffa_render shaders)

add_library(ffa_native_presentation STATIC
    src/app/native_player_presentation.cpp
    src/app/native_reference_palette.cpp
)
target_include_directories(ffa_native_presentation PUBLIC src)
target_link_libraries(ffa_native_presentation PUBLIC ffa_native_game ffa_render)

# ROM-decoded room art and repository-authored scene assets are shared by the embedded renderer
# and the standalone native remake, but they do not need the guest machine or guest state view.
add_library(ffa_native_assets STATIC
    src/app/rom_room_scene.cpp
    src/app/scene_assets.cpp
)
target_include_directories(ffa_native_assets PUBLIC src)
target_link_libraries(ffa_native_assets PUBLIC ffa_render ffa_world)

# Physical player input is shared by the embedded oracle and the standalone native session. It
# owns no game state, so either runtime can consume the same keyboard/gamepad contract.
add_library(ffa_input STATIC src/app/player_input.cpp)
target_include_directories(ffa_input PUBLIC src)
target_link_libraries(ffa_input PUBLIC SDL3::SDL3)

# ── probe: does the port's reimplementation agree with the running game? ───────────────────────
add_library(ffa_probe STATIC
    src/probe/autopilot.cpp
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

# Forced guest fixture plus read-only trace sink for action-by-action SameBoy oracle data.
# It is a separate process and target: the shipping entry point remains composition-only and the
# fixture's deliberate guest mutation cannot leak into an ordinary run.
add_library(ffa_npc_action_oracle STATIC
    src/hooks/npc_action_fixture.cpp
    src/probe/npc_action_trace.cpp
)
target_include_directories(ffa_npc_action_oracle PUBLIC src)
target_link_libraries(ffa_npc_action_oracle PUBLIC ffa_gb)

# ── app: the interactive shell ─────────────────────────────────────────────────────────────────
add_library(ffa_app STATIC
    src/app/connected_world.cpp
    src/app/control_panel.cpp
    src/app/gameplay_runtime.cpp
    src/app/input_log.cpp
    src/app/live_geometry_cache.cpp
    src/app/native_background.cpp
    src/app/native_actors.cpp
    src/app/native_obj_atlas.cpp
    src/app/native_obj_atlas_checkpoint.cpp
    src/app/native_obj_palette.cpp
    src/app/native_obj_palette_checkpoint.cpp
    src/app/native_renderer_checkpoint.cpp
    src/app/native_renderer_state.cpp
    src/app/live_scene.cpp
    src/app/rml_renderer.cpp
    src/app/window.cpp
    ${rmlui_SOURCE_DIR}/Backends/RmlUi_Platform_SDL.cpp
)
target_include_directories(ffa_app PUBLIC src PRIVATE ${rmlui_SOURCE_DIR}/Backends)
target_compile_definitions(ffa_app PRIVATE RMLUI_SDL_VERSION_MAJOR=3)
target_link_libraries(ffa_app PUBLIC ffa_game ffa_input ffa_render ffa_native_assets SDL3::SDL3 RmlUi::Core)

add_library(ffa_native_authored_world STATIC src/app/native_authored_world.cpp)
target_include_directories(ffa_native_authored_world PUBLIC src)
target_link_libraries(ffa_native_authored_world PUBLIC ffa_native_session ffa_native_presentation ffa_native_assets)

add_library(ffa_native_window STATIC src/app/native_world_window.cpp)
target_include_directories(ffa_native_window PUBLIC src)
target_link_libraries(ffa_native_window PUBLIC ffa_input ffa_native_session ffa_native_presentation ffa_native_authored_world)

# Runtime UI data is copied next to the binary. The font comes from RmlUi's own MIT-licensed sample
# assets; keeping one configured copy avoids committing a binary font to this source tree.
file(MAKE_DIRECTORY ${CMAKE_BINARY_DIR}/data/ui)
file(COPY ${CMAKE_CURRENT_SOURCE_DIR}/data/ui/ DESTINATION ${CMAKE_BINARY_DIR}/data/ui)
configure_file(${rmlui_SOURCE_DIR}/Samples/assets/LatoLatin-Regular.ttf
               ${CMAKE_BINARY_DIR}/data/ui/LatoLatin-Regular.ttf COPYONLY)

add_executable(ffa src/main.cpp)
target_link_libraries(ffa PRIVATE ffa_app ffa_hooks ffa_probe)

# Guest-independent visual proof of the native world path. This remains a diagnostic until the
# native session owns enough FFA rules, actors, and UI to replace the default launcher honestly.
add_executable(ffa-native-world src/app/native_world_probe_main.cpp)
target_link_libraries(ffa-native-world PRIVATE ffa_native_authored_world ffa_native_window)

add_executable(ffa-npc-action-oracle src/app/npc_action_oracle_main.cpp)
target_link_libraries(ffa-npc-action-oracle PRIVATE ffa_npc_action_oracle)

add_executable(ffa-guest-routine-oracle src/app/guest_routine_oracle_main.cpp)
target_link_libraries(ffa-guest-routine-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-new-game-state-oracle src/app/new_game_state_oracle_main.cpp)
target_link_libraries(ffa-new-game-state-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-player-shield-contact-oracle src/app/player_shield_contact_oracle_main.cpp)
target_link_libraries(ffa-player-shield-contact-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-level-up-lifecycle-oracle src/app/level_up_lifecycle_oracle_main.cpp)
target_link_libraries(ffa-level-up-lifecycle-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-npc-death-reward-oracle src/app/npc_death_reward_oracle_main.cpp)
target_link_libraries(ffa-npc-death-reward-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-consumable-item-oracle src/app/consumable_item_oracle_main.cpp)
add_executable(ffa-spell-effect-oracle src/app/spell_effect_oracle_main.cpp)
target_link_libraries(ffa-spell-effect-oracle PRIVATE ffa_gb ffa_core)
target_link_libraries(ffa-consumable-item-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-npc-status-effect-oracle src/app/npc_status_effect_oracle_main.cpp)
target_link_libraries(ffa-npc-status-effect-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-player-status-consequence-oracle src/app/player_status_consequence_oracle_main.cpp)
target_link_libraries(ffa-player-status-consequence-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-sfx-register-oracle src/app/sfx_register_oracle_main.cpp)
target_link_libraries(ffa-sfx-register-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-music-register-oracle src/app/music_register_oracle_main.cpp)
target_link_libraries(ffa-music-register-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-player-attack-oracle src/app/player_attack_oracle_main.cpp)
target_link_libraries(ffa-player-attack-oracle PRIVATE ffa_gb ffa_core)

add_executable(ffa-npc-damage-recovery-oracle src/app/npc_damage_recovery_oracle_main.cpp)
target_link_libraries(ffa-npc-damage-recovery-oracle PRIVATE ffa_gb ffa_core)
add_executable(ffa-save-contract-oracle src/app/save_contract_oracle_main.cpp)
target_link_libraries(ffa-save-contract-oracle PRIVATE ffa_gb ffa_core)

# ── tests ───────────────────────────────────────────────────────────────────────────────────────
enable_testing()
add_executable(ffa_core_tests tests/core_tests.cpp)
target_link_libraries(ffa_core_tests PRIVATE ffa_core)
add_test(NAME core COMMAND ffa_core_tests)

add_executable(ffa_gb_tests tests/gb_tests.cpp)
target_link_libraries(ffa_gb_tests PRIVATE ffa_gb)
add_test(NAME gb COMMAND ffa_gb_tests)
set_tests_properties(gb PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_autopilot_tests tests/autopilot_tests.cpp)
target_link_libraries(ffa_autopilot_tests PRIVATE ffa_probe)
add_test(NAME autopilot COMMAND ffa_autopilot_tests)
set_tests_properties(autopilot PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_game_tests tests/game_tests.cpp)
target_link_libraries(ffa_game_tests PRIVATE ffa_game)
add_test(NAME game COMMAND ffa_game_tests)

add_executable(ffa_native_simulation_tests tests/native_simulation_tests.cpp)
target_link_libraries(ffa_native_simulation_tests PRIVATE ffa_native_game)
add_test(NAME native_simulation COMMAND ffa_native_simulation_tests)

add_executable(ffa_native_combat_tests tests/native_combat_tests.cpp)
target_link_libraries(ffa_native_combat_tests PRIVATE ffa_native_game)
add_test(NAME native_combat COMMAND ffa_native_combat_tests)

add_executable(ffa_native_attack_tests tests/native_attack_tests.cpp)
target_link_libraries(ffa_native_attack_tests PRIVATE ffa_native_game)
add_test(NAME native_attack COMMAND ffa_native_attack_tests)

add_executable(ffa_native_player_presentation_tests tests/native_player_presentation_tests.cpp)
target_link_libraries(ffa_native_player_presentation_tests PRIVATE ffa_native_presentation)
add_test(NAME native_player_presentation COMMAND ffa_native_player_presentation_tests)

add_executable(ffa_native_reference_palette_tests tests/native_reference_palette_tests.cpp)
target_link_libraries(ffa_native_reference_palette_tests PRIVATE ffa_native_presentation)
add_test(NAME native_reference_palette COMMAND ffa_native_reference_palette_tests)

add_executable(ffa_aom_world_geometry_tests tests/aom_world_geometry_tests.cpp)
target_link_libraries(ffa_aom_world_geometry_tests PRIVATE ffa_world ffa_native_session)
add_test(NAME aom_world_geometry COMMAND ffa_aom_world_geometry_tests)
set_tests_properties(aom_world_geometry PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_authored_world_geometry_tests tests/authored_world_geometry_tests.cpp)
target_link_libraries(ffa_authored_world_geometry_tests PRIVATE ffa_world ffa_native_session)
add_test(NAME authored_world_geometry COMMAND ffa_authored_world_geometry_tests)
set_tests_properties(authored_world_geometry PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_world_tests tests/world_tests.cpp)
target_link_libraries(ffa_world_tests PRIVATE ffa_world)
add_test(NAME world COMMAND ffa_world_tests)
set_tests_properties(world PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_cliff_embedding_tests tests/cliff_embedding_tests.cpp)
target_link_libraries(ffa_cliff_embedding_tests PRIVATE ffa_world)
add_test(NAME cliff_embedding COMMAND ffa_cliff_embedding_tests)

add_executable(ffa_room_patterns_tests tests/room_patterns_tests.cpp)
target_link_libraries(ffa_room_patterns_tests PRIVATE ffa_world)
add_test(NAME room_patterns COMMAND ffa_room_patterns_tests)
set_tests_properties(room_patterns PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
add_executable(ffa_authored_terrain_tests tests/authored_terrain_tests.cpp)
target_link_libraries(ffa_authored_terrain_tests PRIVATE ffa_world)
add_test(NAME authored_terrain COMMAND ffa_authored_terrain_tests)
set_tests_properties(authored_terrain PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_voxel_surface_tests tests/voxel_surface_tests.cpp)
target_link_libraries(ffa_voxel_surface_tests PRIVATE ffa_world)
add_test(NAME voxel_surface COMMAND ffa_voxel_surface_tests)

add_executable(ffa_room_scene_geometry_tests tests/room_scene_geometry_tests.cpp)
target_link_libraries(ffa_room_scene_geometry_tests PRIVATE ffa_world)
add_test(NAME room_scene_geometry COMMAND ffa_room_scene_geometry_tests)

add_executable(ffa_hooks_tests tests/hooks_tests.cpp)
target_link_libraries(ffa_hooks_tests PRIVATE ffa_hooks)
add_test(NAME hooks COMMAND ffa_hooks_tests)

add_test(NAME npc_action_oracle_selftest COMMAND ffa-npc-action-oracle --selftest)
add_test(NAME player_attack_oracle_selftest COMMAND ffa-player-attack-oracle --selftest)
add_test(NAME npc_damage_recovery_oracle_selftest COMMAND ffa-npc-damage-recovery-oracle --selftest)
add_test(NAME player_shield_contact_oracle_selftest COMMAND ffa-player-shield-contact-oracle --selftest)
add_test(NAME level_up_lifecycle_oracle_selftest COMMAND ffa-level-up-lifecycle-oracle --selftest)
add_test(NAME npc_death_reward_oracle_selftest COMMAND ffa-npc-death-reward-oracle --selftest)
add_test(NAME consumable_item_oracle_selftest COMMAND ffa-consumable-item-oracle --selftest)
add_test(NAME spell_effect_oracle_selftest COMMAND ffa-spell-effect-oracle --selftest)
add_test(NAME npc_status_effect_oracle_selftest COMMAND ffa-npc-status-effect-oracle --selftest)
add_test(NAME player_status_consequence_oracle_selftest COMMAND ffa-player-status-consequence-oracle --selftest)
add_test(NAME sfx_register_oracle_selftest COMMAND ffa-sfx-register-oracle --selftest)
add_test(NAME music_register_oracle_selftest COMMAND ffa-music-register-oracle --selftest)
add_test(NAME save_contract_oracle_selftest COMMAND ffa-save-contract-oracle --selftest)

# The four restored guest-vs-LÖVE differentials whose native legs live under love/oracle/. Their
# --selftest modes exercise the comparator's own validation and mutation rejection against
# fixtures, not product code, so they need no ROM; the live differential runs need the player's own
# files and stay a maintainer command.
foreach(_oracle npc_action npc_damage_recovery player_attack player_status_consequence
               sfx_register new_game_state save_contract level_up_lifecycle spell_effect)
    add_test(NAME ${_oracle}_oracle_comparator_selftest
             COMMAND ${Python3_EXECUTABLE}
                     ${CMAKE_CURRENT_SOURCE_DIR}/tools/check_${_oracle}_oracle.py --selftest)
    set_tests_properties(${_oracle}_oracle_comparator_selftest
                         PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
endforeach()

# The room-script opcode comparator is tools/check_room_script_opcodes.py, not *_oracle.py, so it gets its
# own entry rather than riding a foreach that derives the filename from the id.
add_test(NAME room_script_opcodes_comparator_selftest
         COMMAND ${Python3_EXECUTABLE}
                 ${CMAKE_CURRENT_SOURCE_DIR}/tools/check_room_script_opcodes.py --selftest)
set_tests_properties(room_script_opcodes_comparator_selftest
                     PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_render_tests tests/render_tests.cpp)
target_link_libraries(ffa_render_tests PRIVATE ffa_render)
add_test(NAME render COMMAND ffa_render_tests)

add_executable(ffa_app_tests tests/app_tests.cpp)
target_link_libraries(ffa_app_tests PRIVATE ffa_app)
add_test(NAME app COMMAND ffa_app_tests)
set_tests_properties(app PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(ffa_native_renderer_checkpoint_tests tests/native_renderer_checkpoint_tests.cpp)
target_link_libraries(ffa_native_renderer_checkpoint_tests PRIVATE ffa_app)
add_test(NAME native_renderer_checkpoint COMMAND ffa_native_renderer_checkpoint_tests)
set_tests_properties(native_renderer_checkpoint PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

add_test(NAME tidy_live_geometry
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/live_geometry_cache.cpp)
add_test(NAME tidy_native_reference_palette
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_reference_palette.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/native_reference_palette_tests.cpp)
add_test(NAME tidy_native_combat
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/game/native_combat.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/native_combat_tests.cpp)
add_test(NAME tidy_native_attack
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/game/native_attack.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/native_attack_tests.cpp)
add_test(NAME tidy_connected_world
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/connected_world.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/rom_room_scene.cpp)
add_test(NAME tidy_gameplay_scene
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/gameplay_runtime.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/live_scene.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/scene_assets.cpp)
add_test(NAME tidy_room_props
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/room_prop_geometry.cpp)
add_test(NAME tidy_room_patterns
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/cliff_height_calibration.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/cliff_embedding.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/outdoor_terrain.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/room_patterns.cpp)
add_test(NAME tidy_terrain_layout
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/actor_terrain.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/diorama_mesh.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/room_scene_geometry.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_facade_geometry.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_layout.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_layout_library.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_layout_runtime.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_map_topology.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_polygon.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_support_geometry.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/terrain_wall_geometry.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/authored_terrain_tests.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/room_patterns_tests.cpp)
add_test(NAME tidy_camera_view
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/camera_view.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/lighting.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/projection.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/shadow_map.cpp)
add_test(NAME tidy_diorama
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/diorama.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/diorama_terrain_updates.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/gpu_readback.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/sprite_gpu_cache.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/render/terrain_texture_upload.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/render_tests.cpp)
add_test(NAME tidy_native_rendering
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_actors.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_background.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_obj_atlas.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_obj_atlas_checkpoint.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_obj_palette.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_obj_palette_checkpoint.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_renderer_checkpoint.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_renderer_state.cpp)
add_test(NAME tidy_machine
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/gb/machine.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/gb_tests.cpp)
add_test(NAME tidy_npc_action_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/npc_action_oracle_main.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/hooks/npc_action_fixture.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/probe/npc_action_trace.cpp)
add_test(NAME tidy_guest_routine_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/guest_routine_oracle_main.cpp)
add_test(NAME tidy_new_game_state_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/new_game_state_oracle_main.cpp)
add_test(NAME tidy_player_attack_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/player_attack_oracle_main.cpp)
add_test(NAME tidy_npc_damage_recovery_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/npc_damage_recovery_oracle_main.cpp)
add_test(NAME tidy_player_shield_contact_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/player_shield_contact_oracle_main.cpp)
add_test(NAME tidy_npc_death_reward_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/npc_death_reward_oracle_main.cpp)
add_test(NAME tidy_consumable_item_oracle
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/consumable_item_oracle_main.cpp)
add_test(NAME tidy_native_simulation
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/game/native_simulation.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/native_simulation_tests.cpp)
add_test(NAME tidy_native_player_presentation
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_player_presentation.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/native_player_presentation_tests.cpp)
add_test(NAME tidy_native_window
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_world_window.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/player_input.cpp)
add_test(NAME tidy_core_provisioning
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/core/dmg_palette.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/core/rom_source.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/core_tests.cpp)
add_test(NAME tidy_aom_world_geometry
         COMMAND ${CLANG_TIDY_EXE} -p ${CMAKE_BINARY_DIR}
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_game_session.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/app/native_world_navigation.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/aom_world_geometry.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/src/world/aom_world_render_mesh.cpp
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/aom_world_geometry_tests.cpp)

# The product's own Lua suite. tools/check_love_project.py runs it too, but only the full gate gets
# there, so a product regression invisible to the C++ tests hid in the fast loop until this entry
# existed. The selftest resolves data/ relative to the source tree, hence the working directory.
find_program(LUA_EXECUTABLE NAMES luajit lua)
if(LUA_EXECUTABLE)
    add_test(NAME love_lua_selftest COMMAND ${LUA_EXECUTABLE} love/selftest.lua)
    set_tests_properties(love_lua_selftest PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
else()
    message(WARNING "no luajit or lua found; the LÖVE product selftest is not registered")
endif()

# .vox is generated from a reviewable text plan. Keep the committed binary from drifting after a
# sculpt is edited; the weaver's --check path refuses a missing or non-identical output.
file(GLOB VOXEL_PLANS CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/data/diorama/voxels/src/*.vxt")
add_test(NAME woven_models
         COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/vox/weave.py --check
                 ${VOXEL_PLANS})

set(FORMATTED_SOURCES
    src/core/dmg_palette.cpp src/core/dmg_palette.h
    src/core/rom_source.cpp src/core/rom_source.h
    src/app/connected_world.cpp src/app/connected_world.h
    src/app/control_panel.cpp src/app/control_panel.h src/app/control_state.h
    src/app/gameplay_runtime.cpp src/app/gameplay_runtime.h
    src/app/live_geometry_cache.cpp src/app/live_geometry_cache.h
    src/app/live_scene.cpp src/app/live_scene.h
    src/app/native_background.cpp src/app/native_background.h
    src/app/native_actors.cpp src/app/native_actors.h
    src/app/native_obj_atlas.cpp src/app/native_obj_atlas.h src/app/native_obj_atlas_checkpoint.cpp
    src/app/native_obj_palette.cpp src/app/native_obj_palette.h src/app/native_obj_palette_checkpoint.cpp
    src/app/native_renderer_checkpoint.cpp src/app/native_renderer_checkpoint.h
    src/app/native_renderer_state.cpp src/app/native_renderer_state.h
    src/app/native_game_session.cpp src/app/native_game_session.h
    src/app/native_player_presentation.cpp src/app/native_player_presentation.h
    src/app/native_reference_palette.cpp src/app/native_reference_palette.h
    src/app/native_world_window.cpp src/app/native_world_window.h
    src/app/native_world_probe_main.cpp
    src/app/new_game_state_oracle_main.cpp
    src/app/player_attack_oracle_main.cpp
    src/app/npc_damage_recovery_oracle_main.cpp
    src/app/npc_action_oracle_main.cpp
    src/app/consumable_item_oracle_main.cpp
    src/app/npc_death_reward_oracle_main.cpp
    src/app/player_shield_contact_oracle_main.cpp
    src/app/native_world_navigation.cpp src/app/native_world_navigation.h
    src/app/player_input.cpp src/app/player_input.h
    src/app/rml_renderer.cpp src/app/rml_renderer.h
    src/app/rom_room_scene.cpp src/app/rom_room_scene.h
    src/app/scene_assets.cpp src/app/scene_assets.h
    src/app/window.cpp src/app/window.h
    src/game/facing.h src/game/native_simulation.cpp src/game/native_simulation.h src/game/state.h src/game/timing.h
    src/game/native_combat.cpp src/game/native_combat.h src/game/native_attack.cpp src/game/native_attack.h
    src/gb/machine.cpp src/gb/machine.h
    src/hooks/npc_action_fixture.cpp src/hooks/npc_action_fixture.h src/hooks/overrides.h
    src/probe/npc_action_trace.cpp src/probe/npc_action_trace.h src/main.cpp
    src/render/camera_rig.cpp src/render/camera_rig.h
    src/render/camera_view.cpp src/render/camera_view.h
    src/render/diorama.cpp src/render/diorama.h
    src/render/diorama_terrain_updates.cpp
    src/render/gpu_readback.cpp src/render/gpu_readback.h
    src/render/lighting.cpp src/render/lighting.h
    src/render/projection.cpp src/render/projection.h
    src/render/shadow_map.cpp src/render/shadow_map.h
    src/render/sprite_gpu_cache.cpp src/render/sprite_gpu_cache.h
    src/render/terrain_texture_upload.cpp src/render/terrain_texture_upload.h
    src/world/aom_world_geometry.cpp src/world/aom_world_geometry.h
    src/world/aom_world_render_mesh.cpp src/world/aom_world_render_mesh.h
    src/world/diorama_mesh.cpp src/world/diorama_mesh.h
    src/world/cliff_embedding.cpp src/world/cliff_embedding.h
    src/world/metatile_shapes.cpp src/world/metatile_shapes.h
    src/world/outdoor_terrain.cpp src/world/outdoor_terrain.h
    src/world/room_patterns.cpp src/world/room_patterns.h
    src/world/room_scene_geometry.cpp src/world/room_scene_geometry.h
    src/world/room_prop_geometry.cpp src/world/room_prop_geometry.h
    src/world/room_scenes.cpp src/world/room_scenes.h
    src/world/terrain_facade_geometry.cpp src/world/terrain_facade_geometry.h
    src/world/terrain_layout.cpp src/world/terrain_layout.h
    src/world/terrain_layout_library.cpp src/world/terrain_layout_parser.h
    src/world/terrain_layout_runtime.cpp
    src/world/terrain_map_topology.cpp src/world/terrain_map_topology.h
    src/world/terrain_polygon.cpp src/world/terrain_polygon.h
    src/world/terrain_support_geometry.cpp src/world/terrain_support_geometry.h
    src/world/terrain_wall_geometry.cpp src/world/terrain_wall_geometry.h
    src/world/vox_model.h src/world/voxel_surface_mesh.cpp src/world/voxel_surface_mesh.h
    tests/aom_world_geometry_tests.cpp tests/app_tests.cpp tests/authored_terrain_tests.cpp tests/core_tests.cpp
    tests/gb_tests.cpp
    tests/native_renderer_checkpoint_tests.cpp
    tests/native_attack_tests.cpp tests/native_combat_tests.cpp tests/native_player_presentation_tests.cpp tests/native_reference_palette_tests.cpp tests/native_simulation_tests.cpp
    tests/render_tests.cpp tests/room_patterns_tests.cpp tests/room_scene_geometry_tests.cpp
    tests/voxel_surface_tests.cpp tests/world_tests.cpp)
add_test(NAME format COMMAND ${CLANG_FORMAT_EXE} --dry-run --Werror ${FORMATTED_SOURCES})
set_tests_properties(format PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
add_test(NAME structure COMMAND ${Python3_EXECUTABLE}
         ${CMAKE_CURRENT_SOURCE_DIR}/tools/check_structure.py)
# The authored plateau heights' cache-free invariants: every anchor resolves to a decoded FFA
# horizontal component and every height is inside the authored span. The AoM cross-check that
# measures the heights against the private cache is a maintainer command, not a gate entry.
add_test(NAME plateau_heights_selftest
         COMMAND ${Python3_EXECUTABLE}
                 ${CMAKE_CURRENT_SOURCE_DIR}/tools/check_plateau_heights.py --selftest)
set_tests_properties(plateau_heights_selftest
                     PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
# The AoM cache decode, floor sampling, per-room draft and compare on synthetic caches; the real
# measurements need the private cache and stay maintainer commands.
add_test(NAME aom_plateau_measurement_selftest
         COMMAND ${Python3_EXECUTABLE}
                 ${CMAKE_CURRENT_SOURCE_DIR}/tools/measure_plateau_heights.py --selftest)
add_test(NAME aom_room_reference_selftest
         COMMAND ${Python3_EXECUTABLE}
                 ${CMAKE_CURRENT_SOURCE_DIR}/tools/aom_room_reference.py --selftest)
# The archive import's LH, SCol, clipping and sparse-cache rules without an archive.
add_test(NAME aom_world_import_selftest
         COMMAND ${Python3_EXECUTABLE}
                 ${CMAKE_CURRENT_SOURCE_DIR}/tools/aom_world_import.py --selftest)
# The Smd3 model decoder and the per-cell AoM surface classes on synthetic models and rooms.
add_test(NAME aom_smdl_selftest
         COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/aom_smdl.py --selftest)
add_test(NAME aom_surfaces_selftest
         COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/aom_surfaces.py --selftest)
# Every room-draft rule (levels, climbs, seams, corridor touch, local reach) on synthetic rooms,
# checked through the shipping Lua owners under luajit.
add_test(NAME room_draft_selftest
         COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/room_draft.py --selftest)
set_tests_properties(aom_plateau_measurement_selftest aom_room_reference_selftest aom_world_import_selftest
                     aom_smdl_selftest aom_surfaces_selftest room_draft_selftest
                     PROPERTIES WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
