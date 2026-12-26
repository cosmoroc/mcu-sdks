// The inline functions of TinyUSB for USB devices, such as `tud_task`. See `functions.c`.

// The functions that only TinyUSB itself needs stay inline.
#include "common/tusb_common.h"
#include "osal/osal.h"

#define static

#include "tusb.h"
