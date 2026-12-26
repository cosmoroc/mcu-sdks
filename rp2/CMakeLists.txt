# Compiles the Pico SDK for one chip in one CPU mode, such as rp2350a-riscv.
#
# The target `sdk` has every file of the SDK that programs can use. A few of those files
# depend on the board. They are compiled again for each board, in the target
# `board_<name>`. `tools/pack.zig` turns the results into the files of a release.
cmake_minimum_required(VERSION 3.30)

set(CHIP "" CACHE STRING "rp2040, rp2350a-arm, rp2350a-riscv, rp2350b-arm, or rp2350b-riscv")
string(REGEX MATCH "^[^-]+" mcu "${CHIP}")
# The SDK always builds for a board. Any of the chip's boards with Wi-Fi will do.
if(CHIP STREQUAL "rp2040")
    set(PICO_BOARD pico_w)
    set(PICO_PLATFORM rp2040)
elseif(CHIP MATCHES "^rp2350[ab]-(arm|riscv)$")
    set(PICO_BOARD_FOR_rp2350a pico2_w)
    set(PICO_BOARD_FOR_rp2350b pimoroni_pico_plus2_w_rp2350)
    set(PICO_BOARD ${PICO_BOARD_FOR_${mcu}})
    set(PLATFORM_FOR_arm rp2350-arm-s)
    set(PLATFORM_FOR_riscv rp2350-riscv)
    set(PICO_PLATFORM ${PLATFORM_FOR_${CMAKE_MATCH_1}})
else()
    message(FATAL_ERROR "Unknown CHIP: '${CHIP}'")
endif()

set(PICO_SDK_PATH "${CMAKE_CURRENT_LIST_DIR}/../.cache/pico-sdk" CACHE PATH "Pico SDK checkout")
include("${PICO_SDK_PATH}/external/pico_sdk_import.cmake")
project(rp2 C CXX ASM)
# Some messages contain the path of their source file. Leave out where this was built.
add_compile_options("-ffile-prefix-map=${PICO_SDK_PATH}=pico-sdk"
    "-ffile-prefix-map=${CMAKE_CURRENT_LIST_DIR}=rp2")
list(APPEND PICO_CONFIG_HEADER_FILES "${CMAKE_CURRENT_LIST_DIR}/config/sdk_config.h")
pico_sdk_init()

include(sdk.cmake)
include(boards.cmake)
