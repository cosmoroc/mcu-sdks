// Makes the SDK's inline functions, such as `gpio_put`, available to other languages.
//
// The SDK declares about 800 functions `static inline` in its headers, so they are in no
// object file. Without `static`, the compiler also emits a normal copy of each one here.
// This needs `-fgnu89-inline`, since a plain `inline` has another meaning in newer C.

// Headers of the C library and the compiler come first, because their functions stay inline.
#include <assert.h>
#ifndef __riscv
#include <arm_acle.h>
#endif
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

#define static

#include "pico.h"
#undef PICO_DEFAULT_UART
#include "hardware/adc.h"
#include "hardware/boot_lock.h"
#include "hardware/claim.h"
#include "hardware/clocks.h"
#include "hardware/divider.h"
#include "hardware/dma.h"
#include "hardware/exception.h"
#include "hardware/flash.h"
#include "hardware/gpio.h"
#include "hardware/i2c.h"
#include "hardware/interp.h"
#include "hardware/irq.h"
#include "hardware/pio.h"
#include "hardware/pio_instructions.h"
#include "hardware/pll.h"
#include "hardware/pwm.h"
#include "hardware/resets.h"
#include "hardware/rosc.h"
#include "hardware/spi.h"
#include "hardware/sync.h"
#include "hardware/ticks.h"
#include "hardware/timer.h"
#include "hardware/uart.h"
#include "hardware/vreg.h"
#include "hardware/watchdog.h"
#include "hardware/xip_cache.h"
#include "hardware/xosc.h"
#include "pico/aon_timer.h"
#include "pico/async_context_poll.h"
#include "pico/async_context_threadsafe_background.h"
#include "pico/binary_info.h"
#include "pico/bit_ops.h"
#include "pico/bootrom.h"
#include "pico/critical_section.h"
#include "pico/divider.h"
#include "pico/double.h"
#include "pico/fix/rp2040_usb_device_enumeration.h"
#include "pico/flash.h"
#include "pico/float.h"
#include "pico/i2c_slave.h"
#include "pico/low_power.h"
#include "pico/malloc.h"
#include "pico/multicore.h"
#include "pico/mutex.h"
#include "pico/rand.h"
#include "pico/runtime_init.h"
#include "pico/sem.h"
#include "pico/stdio.h"
#include "pico/stdio_rtt.h"
#include "pico/stdio_semihosting.h"
#include "pico/stdio_uart.h"
#include "pico/stdio_usb.h"
#include "pico/time.h"
#include "pico/unique_id.h"
#include "pico/util/datetime.h"
#include "pico/util/fixed_bitset.h"
#include "pico/util/pheap.h"
#include "pico/util/queue.h"

#if PICO_RP2040
#include "hardware/rtc.h"
#else
#include "hardware/powman.h"
#include "hardware/psram.h"
#include "hardware/riscv_platform_timer.h"
#include "hardware/sha256.h"
#include "pico/sha256.h"
#ifdef __riscv
#include "hardware/hazard3.h"
#include "hardware/riscv.h"
#else
#include "hardware/gpio_coproc.h"
#include "hardware/rcp.h"
#endif
#endif

// The SDK also has these in an object file, on the RP2350 in Arm mode.
#pragma weak int2float
#pragma weak uint2float
// This depends on the board, so `board.c` replaces it.
#pragma weak uart_default_tx_wait_blocking
