#pragma once

// The SDK includes this in every file, after the header of the board.

// Show each board's own name over USB. The board's object file has these.
#ifndef __ASSEMBLER__
extern const char usb_manufacturer_name[];
extern const char usb_product_name[];
#endif
#define USBD_MANUFACTURER usb_manufacturer_name
#define USBD_PRODUCT usb_product_name
#define USBD_DESC_STR_MAX 64

// This would be the day the SDK was built, not the program.
#define PICO_NO_BI_PROGRAM_BUILD_DATE 1

// Support every revision of the chips, whichever ones a board was sold with.
#if PICO_RP2040
#undef PICO_RP2040_B0_SUPPORTED
#undef PICO_RP2040_B1_SUPPORTED
#define PICO_RP2040_B0_SUPPORTED 1
#define PICO_RP2040_B1_SUPPORTED 1
#else
#undef PICO_RP2350_A2_SUPPORTED
#define PICO_RP2350_A2_SUPPORTED 1
#endif
