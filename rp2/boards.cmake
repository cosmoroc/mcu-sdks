# The targets `board_<name>` and `facts_<name>`, for each board in `boards.txt` that has
# this chip.

# The SDK's files that depend on the board. `pack check` finds out if one is missing.
set(board_sources
    src/rp2_common/hardware_flash/flash.c
    src/rp2_common/hardware_xosc/xosc.c
    src/rp2_common/pico_low_power/low_power.c
    src/rp2_common/pico_standard_binary_info/standard_binary_info.c
    src/rp2_common/pico_status_led/status_led.c
    src/rp2_common/pico_stdio_uart/stdio_uart.c
    src/rp2_common/pico_usb_reset/usb_reset.c)
if(mcu MATCHES "^rp2350")
    list(APPEND board_sources src/rp2_common/hardware_psram/psram.c)
endif()
set(wireless_board_sources
    lib/cyw43-driver/src/cyw43_ctrl.c
    src/rp2_common/pico_btstack/btstack_flash_bank.c
    src/rp2_common/pico_cyw43_driver/cyw43_bus_pio_spi.c
    src/rp2_common/pico_cyw43_driver/cyw43_driver.c)

# The SDK includes this in every file.
set(sdk_config "")
foreach(file IN LISTS PICO_CONFIG_HEADER_FILES)
    string(APPEND sdk_config "#include \"${file}\"\n")
endforeach()

# Compile the sources of a target like those of `sdk`, but for another board.
function(compile_for_board target board header_file)
    set(config_dir "${CMAKE_BINARY_DIR}/board-config/${board}")
    string(REGEX REPLACE "[^\"]*/boards/${PICO_BOARD}\\.h" "${header_file}" config "${sdk_config}")
    file(CONFIGURE OUTPUT "${config_dir}/pico/config_autogen.h" CONTENT "${config}" @ONLY)
    target_include_directories(${target} BEFORE PRIVATE
        "${config_dir}" "$<TARGET_PROPERTY:sdk,INCLUDE_DIRECTORIES>")
    target_compile_definitions(${target} PRIVATE
        "$<FILTER:$<TARGET_PROPERTY:sdk,COMPILE_DEFINITIONS>,EXCLUDE,^PICO_BOARD=>"
        "PICO_BOARD=\"${board}\"")
    target_compile_options(${target} PRIVATE "$<TARGET_PROPERTY:sdk,COMPILE_OPTIONS>")
    # Some headers are generated when `sdk` is built.
    add_dependencies(${target} sdk)
endfunction()

set(manifest "")
file(STRINGS boards.txt lines REGEX "^[^# ]")
foreach(line IN LISTS lines)
    if(NOT line MATCHES "^([^ ]+) +(.+) \\| (.+)$")
        message(FATAL_ERROR "Invalid line in boards.txt: ${line}")
    endif()
    set(board "${CMAKE_MATCH_1}")
    set(maker "${CMAKE_MATCH_2}")
    set(name "${CMAKE_MATCH_3}")

    set(header_file "${CMAKE_CURRENT_LIST_DIR}/boards/${board}.h")
    if(NOT EXISTS "${header_file}")
        set(header_file "${PICO_SDK_PATH}/src/boards/include/boards/${board}.h")
    endif()
    file(READ "${header_file}" header)
    if(header MATCHES "PICO_PLATFORM, *rp2040")
        set(board_mcu rp2040)
    elseif(header MATCHES "#define PICO_RP2350A 1")
        set(board_mcu rp2350a)
    elseif(header MATCHES "#define PICO_RP2350A 0")
        set(board_mcu rp2350b)
    else()
        message(FATAL_ERROR "Cannot tell which chip ${board} has")
    endif()
    if(NOT board_mcu STREQUAL mcu)
        continue()
    endif()

    set(sources ${board_sources})
    set(wireless false)
    if(header MATCHES "PICO_CYW43_SUPPORTED, *1")
        set(wireless true)
        list(APPEND sources ${wireless_board_sources})
    endif()
    list(TRANSFORM sources PREPEND "${PICO_SDK_PATH}/")

    add_library(board_${board} OBJECT src/board.c src/board_functions.c src/double_reset.c ${sources})
    compile_for_board(board_${board} ${board} "${header_file}")
    target_compile_definitions(board_${board} PRIVATE "BOARD_MAKER=\"${maker}\"" "BOARD_NAME=\"${name}\"")

    # The code that sets up the flash chip before the program starts.
    pico_define_boot_stage2(boot_${board} "${PICO_DEFAULT_BOOT_STAGE2_FILE}")
    target_include_directories(boot_${board} BEFORE PRIVATE "${CMAKE_BINARY_DIR}/board-config/${board}")

    add_library(facts_${board} OBJECT src/board_facts.c)
    compile_for_board(facts_${board} ${board} "${header_file}")

    string(APPEND manifest "{\"id\": \"${board}\", \"maker\": \"${maker}\", \"name\": \"${name}\", \"wireless\": ${wireless}, "
        "\"facts\": \"$<TARGET_OBJECTS:facts_${board}>\", "
        "\"objects\": [\"$<JOIN:$<TARGET_OBJECTS:board_${board}>,\", \">\", \"$<TARGET_OBJECTS:boot_${board}_library>\"]},\n")
endforeach()
set_source_files_properties(src/board_functions.c PROPERTIES COMPILE_OPTIONS "-fgnu89-inline;-Wno-attributes")
set_source_files_properties(src/double_reset.c PROPERTIES
    INCLUDE_DIRECTORIES "${PICO_SDK_PATH}/src/rp2_common/pico_bootsel_via_double_reset")

string(REGEX REPLACE ",\n$" "" manifest "${manifest}")
list(JOIN board_sources "\", \"" board_files)
list(JOIN wireless_board_sources "\", \"" wireless_board_files)
file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/manifest.json" CONTENT
"{\"chip\": \"${CHIP}\", \"sdk_version\": \"${PICO_SDK_VERSION_STRING}\",
\"board_sources\": [\"${board_files}\", \"${wireless_board_files}\"],
\"usb_host\": [\"$<JOIN:$<TARGET_OBJECTS:usb_host>,\", \">\"],
\"boards\": [\n${manifest}\n]}\n")
