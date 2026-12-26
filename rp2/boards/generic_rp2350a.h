// For boards with an RP2350A that the Pico SDK does not know. None of its pins have a purpose.

#ifndef _BOARDS_GENERIC_RP2350A_H
#define _BOARDS_GENERIC_RP2350A_H

pico_board_cmake_set(PICO_PLATFORM, rp2350)

#define PICO_RP2350A 1

// Hardly any board has a smaller flash chip. The size of a larger one does not matter,
// unless a program stores data at its end.
#define PICO_FLASH_SIZE_BYTES (2 * 1024 * 1024)

// Give the crystal as much time to start as the slowest boards need.
#define PICO_XOSC_STARTUP_DELAY_MULTIPLIER 64

#endif
