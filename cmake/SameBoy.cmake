# SameBoy Core, built as a static library and used strictly through its public API.
#
# Why an existing core rather than a hand-written one: the port's premise is that the original game
# logic is byte-exact. A core written here would take weeks of divergence-chasing to reach a standard
# SameBoy already meets against hardware test ROMs, and every hour of that is spent on something that
# is not this game. It also provides exactly the three hooks this architecture needs — direct WRAM
# access for the state view, a per-instruction execution callback for symbol-keyed native overrides,
# and native loading of the rgbds `.sym` file the disassembly already produces.
#
# It is used UNMODIFIED. If a change ever proves necessary, fork it and re-point the submodule —
# never patch it in place, because a locally-edited submodule silently stops being the thing that
# was verified.

set(SAMEBOY_DIR ${CMAKE_CURRENT_SOURCE_DIR}/third_party/SameBoy)

if(NOT EXISTS ${SAMEBOY_DIR}/Core/gb.c)
    message(FATAL_ERROR
        "third_party/SameBoy is empty. Run: git submodule update --init --recursive")
endif()

file(GLOB SAMEBOY_CORE_SOURCES ${SAMEBOY_DIR}/Core/*.c)

add_library(sameboy_core STATIC ${SAMEBOY_CORE_SOURCES})
target_include_directories(sameboy_core PUBLIC ${SAMEBOY_DIR})
# No GB_DISABLE_* flags. They remove fields from GB_gameboy_t while the sources that use those
# fields still compile — upstream drops the corresponding .c files at the same time. Building Core
# exactly as upstream does keeps it the configuration SameBoy actually tests.
# GB_INTERNAL is what exposes the real GB_gameboy_s layout to Core's own sources; without it they
# compile against the opaque public type and every field access fails. It is deliberately PRIVATE:
# our C++ sees the opaque type, which is what keeps this a public-API integration.
target_compile_definitions(sameboy_core PRIVATE
    _GNU_SOURCE
    GB_INTERNAL
    GB_VERSION="submodule"
    GB_COPYRIGHT_YEAR="2026"
)
set_target_properties(sameboy_core PROPERTIES C_STANDARD 11 C_EXTENSIONS ON)
# Third-party code: its warnings are not this project's to fix, and drowning our own in them would
# make our own warnings useless.
target_compile_options(sameboy_core PRIVATE -w)

# ── boot ROM ────────────────────────────────────────────────────────────────────────────────────
# SameBoy ships its own MIT-licensed boot ROMs in source form. Nothing copyrighted is involved: no
# Nintendo boot ROM is used, needed, or accepted.
#
# The build is delegated to SameBoy's own Makefile rather than reimplemented here. Its rules encode
# rgbds-version-dependent flags and a pb12 compression step for the logo; duplicating that would be
# re-deriving something upstream already states, and getting it subtly wrong produces a boot ROM
# that assembles cleanly and is quietly corrupt.
find_program(RGBASM_EXE rgbasm HINTS ${CMAKE_CURRENT_SOURCE_DIR}/scratch/bin)
if(NOT RGBASM_EXE)
    message(FATAL_ERROR
        "rgbds not found. It builds both the boot ROM and the disassembly gate.\n"
        "Run ./scripts/build-rom.sh once — it builds rgbds v0.9.0 into scratch/ without root.")
endif()
get_filename_component(RGBDS_BIN_DIR ${RGBASM_EXE} DIRECTORY)

set(BOOTROM_BIN ${SAMEBOY_DIR}/build/bin/BootROMs/dmg_boot.bin)
set(BOOTROM_HEADER ${CMAKE_BINARY_DIR}/generated/dmg_boot.h)
set(CGB_BOOTROM_BIN ${SAMEBOY_DIR}/build/bin/BootROMs/cgb_boot.bin)
set(CGB_BOOTROM_HEADER ${CMAKE_BINARY_DIR}/generated/cgb_boot.h)

add_custom_command(
    OUTPUT ${BOOTROM_BIN}
    # SameBoy changes its working directory. A project-relative CCACHE_DIR would otherwise create
    # an untracked cache inside the submodule even though this assembler-only target cannot use it.
    COMMAND ${CMAKE_COMMAND} -E env --unset=CCACHE_DIR "PATH=${RGBDS_BIN_DIR}:$ENV{PATH}"
            make -C ${SAMEBOY_DIR} bootroms
    DEPENDS ${SAMEBOY_DIR}/BootROMs/dmg_boot.asm ${SAMEBOY_DIR}/BootROMs/pb12.c
    COMMENT "Assembling SameBoy's DMG boot ROM (MIT, built from source)"
    VERBATIM
)

# Embed the 256-byte image so the shipped binary has no external data dependency.
add_custom_command(
    OUTPUT ${BOOTROM_HEADER}
    COMMAND ${CMAKE_COMMAND}
            -DIN=${BOOTROM_BIN}
            -DOUT=${BOOTROM_HEADER}
            -DSYMBOL=kDmgBootRom
            -DEXPECTED_SIZE=256
            -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
    DEPENDS ${BOOTROM_BIN} ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
    COMMENT "Embedding dmg_boot.bin"
    VERBATIM
)

add_custom_command(
    OUTPUT ${CGB_BOOTROM_HEADER}
    COMMAND ${CMAKE_COMMAND}
            -DIN=${CGB_BOOTROM_BIN}
            -DOUT=${CGB_BOOTROM_HEADER}
            -DSYMBOL=kCgbBootRom
            -DEXPECTED_SIZE=2304
            -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
    DEPENDS ${BOOTROM_BIN} ${CMAKE_CURRENT_SOURCE_DIR}/cmake/BinToHeader.cmake
    COMMENT "Embedding cgb_boot.bin"
    VERBATIM
)

add_custom_target(bootrom DEPENDS ${BOOTROM_HEADER} ${CGB_BOOTROM_HEADER})
