# Embed a binary file as a C++ array. Run in script mode: cmake -DIN=... -DOUT=... -DSYMBOL=... -P
#
# EXPECTED_SIZE, when given, is enforced. A boot ROM that assembles to the wrong length would
# otherwise be embedded silently and fail much later as an inscrutable emulator misbehaviour.

if(NOT DEFINED IN OR NOT DEFINED OUT OR NOT DEFINED SYMBOL)
    message(FATAL_ERROR "BinToHeader.cmake requires -DIN= -DOUT= -DSYMBOL=")
endif()
if(NOT EXISTS ${IN})
    message(FATAL_ERROR "BinToHeader.cmake: input does not exist: ${IN}")
endif()

file(SIZE ${IN} _size)
if(_size EQUAL 0)
    message(FATAL_ERROR "BinToHeader.cmake: ${IN} is empty")
endif()
if(DEFINED EXPECTED_SIZE AND NOT _size EQUAL EXPECTED_SIZE)
    message(FATAL_ERROR
        "BinToHeader.cmake: ${IN} is ${_size} bytes, expected ${EXPECTED_SIZE}")
endif()

file(READ ${IN} _hex HEX)
string(REGEX REPLACE "(..)" "0x\\1," _bytes ${_hex})
string(REGEX REPLACE "(0x..,0x..,0x..,0x..,0x..,0x..,0x..,0x..,0x..,0x..,0x..,0x..,)" "\\1\n    "
       _bytes ${_bytes})

get_filename_component(_name ${IN} NAME)
file(WRITE ${OUT}
"// Generated from ${_name} by cmake/BinToHeader.cmake — do not edit.
#pragma once

#include <array>
#include <cstdint>

inline constexpr std::array<std::uint8_t, ${_size}> ${SYMBOL} = {
    ${_bytes}
};
")
