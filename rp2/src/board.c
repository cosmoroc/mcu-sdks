// What differs from board to board, besides the SDK's own code.

#include "pico.h"

// The linker script and `boards.json` use these. They are plain numbers, not variables.
#define NUMBER(name, value) __asm__(".global " #name "\n.set " #name ", " __XSTRING(value))
NUMBER(board_flash_size, PICO_FLASH_SIZE_BYTES);
#ifdef PICO_PSRAM_SIZE_BYTES
NUMBER(board_psram_size, PICO_PSRAM_SIZE_BYTES);
#else
NUMBER(board_psram_size, 0);
#endif

// Weak, so that a program can choose its own names.
__weak const char usb_manufacturer_name[] = BOARD_MAKER;
__weak const char usb_product_name[] = BOARD_NAME;
