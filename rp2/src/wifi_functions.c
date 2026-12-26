// The inline functions of the wireless driver. See `functions.c`.

#include <stdio.h>
#include <string.h>
#include "pico/async_context_threadsafe_background.h"
#include "pico/stdlib.h"
#include "pico/unique_id.h"
#include "lwip/netif.h"

#define static

#include "cyw43.h"
#include "pico/cyw43_arch.h"
