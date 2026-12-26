// TinyUSB's network class, which takes any interface that TinyUSB offers it. TinyUSB offers
// interfaces to the classes of a program first, so this would take the serial port.

#include "tusb.h"

#define netd_open open_any_interface
#include "class/net/ncm_device.c"
#undef netd_open

uint16_t netd_open(uint8_t rhport, tusb_desc_interface_t const *interface, uint16_t max_length) {
    if (interface->bInterfaceClass != TUSB_CLASS_CDC ||
        interface->bInterfaceSubClass != CDC_COMM_SUBCLASS_NETWORK_CONTROL_MODEL) return 0;
    return open_any_interface(rhport, interface, max_length);
}
