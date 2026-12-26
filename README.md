# Precompiled SDKs for MCUs

SDKs for microcontrollers, compiled into object files that any language can link with.
A program needs no SDK sources, CMake, or C compiler. It only needs a linker.

| Family | SDK | Boards |
| --- | --- | --- |
| `rp2` | [Raspberry Pi Pico SDK](https://github.com/raspberrypi/pico-sdk) 2.3.1, with its Wi-Fi, Bluetooth, USB and TLS libraries, and the C library newlib | [85 boards](rp2/boards.txt) with an RP2040 or RP2350, and a generic one for each chip, in Arm and RISC-V mode |

## Using a release

A release is one file, `mcu-sdks.tar.zst`. For the RP2040 and RP2350 it has:

```
mcu-sdks/VERSION
mcu-sdks/LICENSE
mcu-sdks/rp2/
    boards.json             every board: its chip, memory and pins, and the files to link
    chips/<chip>/
        sdk.o               the SDK, with lwIP, Mbed TLS and TinyUSB, and the C library
        wifi.o              the driver of the wireless chip
        bluetooth.o         BTstack
        memmap.ld           the linker script
    boards/<board>.o        the parts of the SDK that depend on the board
    components.json         the open-source component that each function comes from
    licenses/               the licences of these components
```

To build a program for a board, look the board up in `boards.json`. Compile for the
`target` and `target_cpu` of its chip, and link with the files under `link`:

```sh
cd mcu-sdks/rp2
ld.lld --gc-sections -o main.elf main.o \
    chips/rp2350a-riscv/sdk.o boards/pico2_w-riscv.o chips/rp2350a-riscv/wifi.o \
    chips/rp2350a-riscv/memmap.ld
```

- The program defines `main`, with the C calling convention.
- It can call the functions of the SDK, including those that are `static inline` in its
  headers, and the C functions in [`c-functions.txt`](rp2/c-functions.txt).
- `--gc-sections` leaves out what the program does not use. LLD needs no other option, and
  GNU ld needs `-T` before the linker script.
- Boards with a wireless chip always need `wifi.o`, since the chip also controls their LED.
  `bluetooth.o` is only for programs that use Bluetooth.
- `status_led_init` and `status_led_set_state` work with whichever LED a board has.
- To change the names that a board shows over USB, define the strings
  `usb_manufacturer_name` and `usb_product_name`.
- For a board that is not in the list, use `generic_rp2040`, `generic_rp2350a` or
  `generic_rp2350b`. They have no LED or default pins, and assume 2 MB of flash.
- Call `bootsel_via_double_reset` first in `main` to start the USB boot loader when the
  reset button is pressed twice. This delays every start by 0.2 seconds.

### USB

`stdio_init_all` makes a board a USB serial port. A program can also make it a keyboard,
mouse or game controller, MIDI device, USB drive, network adapter, or a device with its own
protocol, and update its firmware over USB (DFU). It defines two functions for this, as in
[`keyboard.zig`](rp2/test/keyboard.zig):

- `tud_descriptor_configuration_cb` returns the USB descriptors. The functions for the
  device and string descriptors can be replaced as well.
- `usbd_app_driver_get_cb` returns TinyUSB's drivers for the device, except the serial
  port, in the order of [`usb_device.h`](rp2/config/usb_device.h).

A program can use other USB devices instead: keyboards, mice, USB drives and serial
adapters, also through a hub. It calls `tuh_init(0)` in place of `stdio_init_all`, and then
`tuh_task` repeatedly, as in [`usb_host.zig`](rp2/test/usb_host.zig).

TinyUSB calls functions of the program, such as `tud_hid_set_report_cb`. If one is missing,
the linker says which.

## Verify a release

```sh
gh attestation verify mcu-sdks.tar.zst --repo cosmoroc/mcu-sdks
```

## Licences

This repo uses the [UPL](LICENSE) license. The bundled components have their own licences.
