// The inline functions of TinyUSB for USB hosts, such as `tuh_task`. See `functions.c`.

// The functions that only TinyUSB itself needs stay inline.
#include "common/tusb_common.h"
#include "osal/osal.h"

#define static

#include "tusb.h"
