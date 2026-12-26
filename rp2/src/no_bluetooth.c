// The Wi-Fi driver starts Bluetooth as well. `bluetooth.o` replaces these functions, so a
// program that leaves it out has Wi-Fi only.

#include "cyw43.h"
#include "pico/btstack_cyw43.h"

__weak bool btstack_cyw43_init(async_context_t *context) {
    (void)context;
    return true;
}

__weak void btstack_cyw43_deinit(async_context_t *context) {
    (void)context;
}

__weak void cyw43_bluetooth_hci_process(void) {
}
