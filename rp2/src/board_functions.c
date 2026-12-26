// The inline functions of the SDK that depend on the board. See `functions.c` for the others.

#include "hardware/gpio.h"
#include "hardware/uart.h"
#ifdef CYW43_WL_GPIO_COUNT
#include "pico/cyw43_arch.h"
#endif

void wait_for_default_uart(void) __asm__("uart_default_tx_wait_blocking");
void wait_for_default_uart(void) {
    uart_default_tx_wait_blocking();
}

#define static
#include "pico/status_led.h"
