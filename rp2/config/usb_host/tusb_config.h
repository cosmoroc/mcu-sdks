#pragma once

// The settings of TinyUSB for programs that use other USB devices, instead of being one.
// The files for USB devices use the SDK's own settings, and those in `usb_device.h`.

#define CFG_TUSB_RHPORT0_MODE OPT_MODE_HOST

// One hub, with a device in each of its four ports.
#define CFG_TUH_HUB 1
#define CFG_TUH_DEVICE_MAX 4
// Devices that describe themselves with more bytes than this do not work.
#define CFG_TUH_ENUMERATION_BUFSIZE 512

// Keyboards, mice, game controllers. One device can count as several.
#define CFG_TUH_HID 12
// USB drives.
#define CFG_TUH_MSC 1
// Serial ports, including the usual adapters that need a driver.
#define CFG_TUH_CDC 2
#define CFG_TUH_CDC_FTDI 1
#define CFG_TUH_CDC_CP210X 1
#define CFG_TUH_CDC_CH34X 1
#define CFG_TUH_CDC_LINE_CONTROL_ON_ENUM (CDC_CONTROL_LINE_STATE_DTR | CDC_CONTROL_LINE_STATE_RTS)
#define CFG_TUH_CDC_LINE_CODING_ON_ENUM { 115200, CDC_LINE_CODING_STOP_BITS_1, CDC_LINE_CODING_PARITY_NONE, 8 }
// Let programs talk to all other devices.
#define CFG_TUH_API_EDPT_XFER 1
