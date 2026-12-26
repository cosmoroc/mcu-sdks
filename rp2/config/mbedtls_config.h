#pragma once

#include "mbedtls/mbedtls_config.h"

/* Use the Pico SDK entropy hook and application-provided I/O. */
#define MBEDTLS_NO_PLATFORM_ENTROPY
#define MBEDTLS_ENTROPY_HARDWARE_ALT
#define MBEDTLS_PLATFORM_MS_TIME_ALT
/* The SDK's lwIP TLS adapter uses Mbed TLS 3 internal fields. */
#define MBEDTLS_ALLOW_PRIVATE_ACCESS
#undef MBEDTLS_NET_C
#undef MBEDTLS_FS_IO
#undef MBEDTLS_TIMING_C
#undef MBEDTLS_PSA_CRYPTO_STORAGE_C
#undef MBEDTLS_PSA_ITS_FILE_C
