// For boards with an RP2040 that the Pico SDK does not know. None of its pins have a purpose.

#ifndef _BOARDS_GENERIC_RP2040_H
#define _BOARDS_GENERIC_RP2040_H

pico_board_cmake_set(PICO_PLATFORM, rp2040)

// Hardly any board has a smaller flash chip. The size of a larger one does not matter,
// unless a program stores data at its end.
#define PICO_FLASH_SIZE_BYTES (2 * 1024 * 1024)
// Read it in the way that every flash chip supports.
#define PICO_BOOT_STAGE2_CHOOSE_GENERIC_03H 1
#define PICO_FLASH_SPI_CLKDIV 4

// Give the crystal as much time to start as the slowest boards need.
#define PICO_XOSC_STARTUP_DELAY_MULTIPLIER 64

#endif
