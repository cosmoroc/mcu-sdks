#pragma once

// The settings of TinyUSB's device classes. Only the files of these classes include this.
// TinyUSB itself has none of them built in. A program picks the ones it needs, by
// returning their drivers from `usbd_app_driver_get_cb`. It has to return them in the order
// below, because some also accept the interfaces of classes before them. The driver of the
// SDK's reset interface comes before all of these.

#include "tusb_config.h"

// USB drives. The buffer is as large as a sector of the flash chip.
#define CFG_TUD_MSC 1
#define CFG_TUD_MSC_EP_BUFSIZE 4096
// Keyboards, mice, game controllers.
#define CFG_TUD_HID 4
#define CFG_TUD_MIDI 1
#define CFG_TUD_MIDI_RX_BUFSIZE 64
#define CFG_TUD_MIDI_TX_BUFSIZE 64
// Protocols of the program's own.
#undef CFG_TUD_VENDOR
#define CFG_TUD_VENDOR 1
// Firmware updates, in blocks as large as a sector of the flash chip.
#define CFG_TUD_DFU_RUNTIME 1
#define CFG_TUD_DFU 1
#define CFG_TUD_DFU_XFER_BUFSIZE 4096
// Network adapters.
#define CFG_TUD_NCM 1
