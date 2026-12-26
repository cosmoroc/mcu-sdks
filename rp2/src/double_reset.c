// Lets programs choose whether pressing reset twice starts the USB boot loader. The SDK's
// library for this would add 0.2 seconds to the start of every program.

#include "pico.h"
#include "pico/binary_info.h"
#include "pico/bootrom.h"
#include "pico/time.h"
#if !PICO_RP2040
#include "hardware/structs/powman.h"
#endif

#define PICO_NO_BI_BOOTSEL_VIA_DOUBLE_RESET 1
// Keep the SDK's function from running before `main`.
#define constructor unused
#include "pico_bootsel_via_double_reset.c"
#undef constructor

// Start the boot loader if this is the second reset in a row. Otherwise, wait for one.
// Programs call this first.
void bootsel_via_double_reset(void) {
    boot_double_tap_check();
}
