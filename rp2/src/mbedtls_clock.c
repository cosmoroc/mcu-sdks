#include "mbedtls/platform_time.h"
#include "pico/time.h"

// Mbed TLS has no clock for bare-metal systems, and asks for this function instead.
mbedtls_ms_time_t mbedtls_ms_time(void) {
    return to_us_since_boot(get_absolute_time()) / 1000;
}
