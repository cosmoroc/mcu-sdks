# The target `sdk`: everything in the SDK, whether or not a program will use it. Linkers
# remove what a program does not call.

add_executable(sdk
    src/functions.c
    src/mbedtls_clock.c
    src/no_bluetooth.c
    src/usb_device_functions.c
    src/usb_network.c
    src/wifi_functions.c)
# The SDK's list of Mbed TLS files lacks this one, which others call.
target_sources(sdk PRIVATE "${PICO_SDK_PATH}/lib/mbedtls/library/x509write.c")
target_include_directories(sdk PRIVATE config)
target_link_libraries(sdk PRIVATE
    pico_stdlib
    hardware_adc hardware_dma hardware_exception hardware_i2c hardware_interp hardware_pio
    hardware_pwm hardware_resets hardware_rosc hardware_spi
    pico_aon_timer pico_async_context_poll pico_async_context_threadsafe_background
    pico_i2c_slave pico_low_power pico_mbedtls pico_multicore pico_rand pico_status_led
    pico_stdio_semihosting)

# Libraries that only some chips have.
foreach(library IN ITEMS
    hardware_rtc hardware_powman hardware_psram hardware_riscv_platform_timer
    hardware_sha256 hardware_dcp hardware_rcp hardware_riscv hardware_hazard3 pico_sha256)
    if(TARGET ${library})
        target_link_libraries(sdk PRIVATE ${library})
    endif()
endforeach()

# Wi-Fi and Bluetooth, for boards with a CYW43439.
target_link_libraries(sdk PRIVATE
    pico_cyw43_arch_lwip_threadsafe_background
    pico_lwip_http pico_lwip_iperf pico_lwip_mbedtls pico_lwip_mdns pico_lwip_mqtt
    pico_lwip_netbios pico_lwip_smtp pico_lwip_snmp pico_lwip_sntp pico_lwip_tftp
    pico_btstack_ble pico_btstack_bnep_lwip pico_btstack_classic pico_btstack_cyw43
    pico_btstack_flash_bank pico_btstack_mesh pico_btstack_sbc_decoder pico_btstack_sbc_encoder)

pico_enable_stdio_uart(sdk 1)
pico_enable_stdio_usb(sdk 1)
pico_enable_stdio_rtt(sdk 1)

# TinyUSB's device classes. The SDK compiles their files too, but with nothing in them.
set(usb_classes
    dfu/dfu_device.c dfu/dfu_rt_device.c hid/hid_device.c midi/midi_device.c
    msc/msc_device.c vendor/vendor_device.c)
list(TRANSFORM usb_classes PREPEND "${PICO_SDK_PATH}/lib/tinyusb/src/class/")
set(usb_device_options -include "${CMAKE_CURRENT_LIST_DIR}/config/usb_device.h")
set_source_files_properties(${usb_classes} src/usb_network.c PROPERTIES COMPILE_OPTIONS "${usb_device_options}")

# TinyUSB again, for programs that use other USB devices instead of being one. `pack chip`
# adds this to the SDK. It keeps the functions that both versions have apart.
get_target_property(usb_common_sources tinyusb_common_base INTERFACE_SOURCES)
get_target_property(usb_host_sources tinyusb_host_base INTERFACE_SOURCES)
add_library(usb_host OBJECT src/usb_host_functions.c ${usb_common_sources} ${usb_host_sources})
target_include_directories(usb_host BEFORE PRIVATE
    config/usb_host "$<TARGET_PROPERTY:sdk,INCLUDE_DIRECTORIES>")
target_compile_definitions(usb_host PRIVATE "$<TARGET_PROPERTY:sdk,COMPILE_DEFINITIONS>")
target_compile_options(usb_host PRIVATE "$<TARGET_PROPERTY:sdk,COMPILE_OPTIONS>")
# Some headers are generated when `sdk` is built.
add_dependencies(usb_host sdk)

set(inline_options -fgnu89-inline -Wno-attributes)
set_source_files_properties(src/functions.c src/usb_host_functions.c src/wifi_functions.c PROPERTIES
    COMPILE_OPTIONS "${inline_options}")
set_source_files_properties(src/usb_device_functions.c PROPERTIES
    COMPILE_OPTIONS "${inline_options};${usb_device_options}")
# `stdio_init_all` would crash the program without a debugger if it also started
# semihosting. Programs can still call `stdio_semihosting_init`.
set_source_files_properties("${PICO_SDK_PATH}/src/rp2_common/pico_stdio/stdio.c" PROPERTIES
    COMPILE_OPTIONS "-ULIB_PICO_STDIO_SEMIHOSTING")
if(CHIP MATCHES "riscv")
    # This file calls an odd address, which LLD cannot turn into a shorter jump.
    set_source_files_properties("${PICO_SDK_PATH}/src/rp2_common/hardware_flash/flash.c" PROPERTIES
        COMPILE_OPTIONS -mno-relax)
endif()

# These replace the sizes in the linker script with symbols of the board's file.
pico_add_linker_script_override_path(sdk "${CMAKE_CURRENT_LIST_DIR}/config"
    FILES pico_flash_region.ld pico_psram_region.ld)

# Instead of linking, record how GCC would do it. `pack chip` starts from that.
set_target_properties(sdk PROPERTIES
    LINKER_LANGUAGE CXX
    CXX_LINKER_LAUNCHER "${PACK_TOOL};capture;${CMAKE_BINARY_DIR}/link.json"
    LINK_DEPENDS "${PACK_TOOL}")
