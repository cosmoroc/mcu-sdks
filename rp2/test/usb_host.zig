//! Uses keyboards, mice, USB drives and serial adapters that are plugged into the board,
//! which needs a USB OTG adapter and its own power supply. The LED is on while something is
//! plugged in, and goes off for as long as a key or button is pressed. The serial port on
//! the board's pins shows the details.

extern fn stdio_uart_init() callconv(.c) void;
extern fn printf(format: [*:0]const u8, ...) callconv(.c) c_int;
extern fn status_led_init() callconv(.c) bool;
extern fn status_led_set_state(on: bool) callconv(.c) bool;

extern fn tuh_init(port: u8) callconv(.c) bool;
extern fn tuh_task() callconv(.c) void;
extern fn tuh_vid_pid_get(device: u8, vendor: *u16, product: *u16) callconv(.c) bool;
extern fn tuh_hid_receive_report(device: u8, index: u8) callconv(.c) bool;
extern fn tuh_msc_get_block_count(device: u8, unit: u8) callconv(.c) u32;
extern fn tuh_msc_get_block_size(device: u8, unit: u8) callconv(.c) u32;

export fn tuh_mount_cb(device: u8) callconv(.c) void {
    var vendor: u16 = 0;
    var product: u16 = 0;
    _ = tuh_vid_pid_get(device, &vendor, &product);
    _ = printf("Device %u: %04x:%04x\r\n", @as(c_uint, device), @as(c_uint, vendor), @as(c_uint, product));
    _ = status_led_set_state(true);
}

export fn tuh_umount_cb(device: u8) callconv(.c) void {
    _ = printf("Device %u: unplugged\r\n", @as(c_uint, device));
    _ = status_led_set_state(false);
}

export fn tuh_hid_mount_cb(device: u8, index: u8, _: [*]const u8, _: u16) callconv(.c) void {
    _ = printf("Device %u: keyboard, mouse or similar\r\n", @as(c_uint, device));
    _ = tuh_hid_receive_report(device, index);
}

export fn tuh_hid_report_received_cb(device: u8, index: u8, report: [*]const u8, length: u16) callconv(.c) void {
    _ = printf("Device %u:", @as(c_uint, device));
    var pressed = false;
    for (report[0..length]) |byte| {
        _ = printf(" %02x", @as(c_uint, byte));
        pressed = pressed or byte != 0;
    }
    _ = printf("\r\n");
    _ = status_led_set_state(!pressed);
    _ = tuh_hid_receive_report(device, index);
}

export fn tuh_msc_mount_cb(device: u8) callconv(.c) void {
    const blocks: u64 = tuh_msc_get_block_count(device, 0);
    const size = blocks * tuh_msc_get_block_size(device, 0) / (1024 * 1024);
    _ = printf("Device %u: drive of %u MiB\r\n", @as(c_uint, device), @as(c_uint, @intCast(size)));
}

export fn tuh_cdc_mount_cb(index: u8) callconv(.c) void {
    _ = printf("Serial port %u\r\n", @as(c_uint, index));
}

export fn main() callconv(.c) c_int {
    stdio_uart_init();
    _ = status_led_init();
    _ = printf("Waiting for USB devices: %u\r\n", @as(c_uint, @intFromBool(tuh_init(0))));
    while (true) tuh_task();
}
