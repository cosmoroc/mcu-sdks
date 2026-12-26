//! A USB keyboard that also stays a serial port, to try a board with. It presses Caps Lock
//! ten times, and its LED shows whether the computer has Caps Lock on. Pressing the reset
//! button twice starts the USB boot loader.

const Driver = extern struct {
    name: ?[*:0]const u8 = null,
    init: *const fn () callconv(.c) void,
    deinit: ?*const fn () callconv(.c) bool = null,
    reset: *const fn (port: u8) callconv(.c) void,
    open: *const fn (port: u8, interface: *const anyopaque, max_length: u16) callconv(.c) u16,
    control: *const fn (port: u8, stage: u8, request: *const anyopaque) callconv(.c) bool,
    transferred: *const fn (port: u8, endpoint: u8, result: c_uint, length: u32) callconv(.c) bool,
    frame: ?*const fn (port: u8, count: u32) callconv(.c) void = null,
};

extern fn bootsel_via_double_reset() callconv(.c) void;
extern fn stdio_init_all() callconv(.c) bool;
extern fn printf(format: [*:0]const u8, ...) callconv(.c) c_int;
extern fn sleep_ms(milliseconds: u32) callconv(.c) void;
extern fn status_led_init() callconv(.c) bool;
extern fn status_led_set_state(on: bool) callconv(.c) bool;
extern fn tud_hid_ready() callconv(.c) bool;
extern fn tud_hid_keyboard_report(id: u8, modifiers: u8, keys: ?*const [6]u8) callconv(.c) bool;

extern fn hidd_init() callconv(.c) void;
extern fn hidd_deinit() callconv(.c) bool;
extern fn hidd_reset(port: u8) callconv(.c) void;
extern fn hidd_open(port: u8, interface: *const anyopaque, max_length: u16) callconv(.c) u16;
extern fn hidd_control_xfer_cb(port: u8, stage: u8, request: *const anyopaque) callconv(.c) bool;
extern fn hidd_xfer_cb(port: u8, endpoint: u8, result: c_uint, length: u32) callconv(.c) bool;

extern fn usb_reset_interface_init() callconv(.c) void;
extern fn usb_reset_interface_reset(port: u8) callconv(.c) void;
extern fn usb_reset_interface_open(port: u8, interface: *const anyopaque, max_length: u16) callconv(.c) u16;
extern fn usb_reset_interface_control_xfer_cb(port: u8, stage: u8, request: *const anyopaque) callconv(.c) bool;
extern fn usb_reset_interface_xfer_cb(port: u8, endpoint: u8, result: c_uint, length: u32) callconv(.c) bool;

/// The serial port is built in. The rest needs a driver.
const drivers = [_]Driver{
    // This lets a computer restart the board into its boot loader.
    .{
        .init = usb_reset_interface_init,
        .reset = usb_reset_interface_reset,
        .open = usb_reset_interface_open,
        .control = usb_reset_interface_control_xfer_cb,
        .transferred = usb_reset_interface_xfer_cb,
    },
    .{
        .init = hidd_init,
        .deinit = hidd_deinit,
        .reset = hidd_reset,
        .open = hidd_open,
        .control = hidd_control_xfer_cb,
        .transferred = hidd_xfer_cb,
    },
};

export fn usbd_app_driver_get_cb(count: *u8) callconv(.c) [*]const Driver {
    count.* = drivers.len;
    return &drivers;
}

/// What the device consists of. The first three interfaces are those of the SDK.
const interfaces =
    // The serial port: two interfaces that belong together, and three endpoints.
    [_]u8{ 8, 0x0b, 0, 2, 2, 2, 0, 0 } ++
    [_]u8{ 9, 0x04, 0, 0, 1, 2, 2, 0, 4 } ++
    [_]u8{ 5, 0x24, 0x00, 0x20, 0x01 } ++
    [_]u8{ 5, 0x24, 0x01, 0, 1 } ++
    [_]u8{ 4, 0x24, 0x02, 6 } ++
    [_]u8{ 5, 0x24, 0x06, 0, 1 } ++
    [_]u8{ 7, 0x05, 0x81, 3, 8, 0, 16 } ++
    [_]u8{ 9, 0x04, 1, 0, 2, 0x0a, 0, 0, 0 } ++
    [_]u8{ 7, 0x05, 0x02, 2, 64, 0, 0 } ++
    [_]u8{ 7, 0x05, 0x82, 2, 64, 0, 0 } ++
    // The restart into the boot loader.
    [_]u8{ 9, 0x04, 2, 0, 0, 0xff, 0, 1, 5 } ++
    // The keyboard, with one endpoint.
    [_]u8{ 9, 0x04, 3, 0, 1, 3, 1, 1, 0 } ++
    [_]u8{ 9, 0x21, 0x11, 0x01, 0, 1, 0x22, keyboard.len, 0 } ++
    [_]u8{ 7, 0x05, 0x83, 3, 8, 0, 10 };
const configuration = [_]u8{ 9, 0x02, 9 + interfaces.len, 0, 4, 1, 0, 0x80, 125 } ++ interfaces;

/// The reports of a keyboard.
const keyboard =
    [_]u8{ 0x05, 0x01, 0x09, 0x06, 0xa1, 0x01 } ++
    // 8 bits for modifiers, such as Shift, and a reserved byte.
    [_]u8{ 0x05, 0x07, 0x19, 0xe0, 0x29, 0xe7, 0x15, 0x00, 0x25, 0x01, 0x95, 0x08, 0x75, 0x01, 0x81, 0x02 } ++
    [_]u8{ 0x95, 0x01, 0x75, 0x08, 0x81, 0x01 } ++
    // 5 bits from the computer for LEDs, and 3 reserved bits.
    [_]u8{ 0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x95, 0x05, 0x75, 0x01, 0x91, 0x02 } ++
    [_]u8{ 0x95, 0x01, 0x75, 0x03, 0x91, 0x01 } ++
    // Up to 6 pressed keys.
    [_]u8{ 0x05, 0x07, 0x19, 0x00, 0x2a, 0xff, 0x00, 0x15, 0x00, 0x26, 0xff, 0x00, 0x95, 0x06, 0x75, 0x08, 0x81, 0x00 } ++
    [_]u8{0xc0};

export fn tud_descriptor_configuration_cb(_: u8) callconv(.c) [*]const u8 {
    return &configuration;
}

export fn tud_hid_descriptor_report_cb(_: u8) callconv(.c) [*]const u8 {
    return &keyboard;
}

export fn tud_hid_get_report_cb(_: u8, _: u8, _: c_uint, _: [*]u8, _: u16) callconv(.c) u16 {
    return 0;
}

/// Whether the computer has Caps Lock on. The SDK handles USB in an interrupt.
var caps_lock: bool = false;

export fn tud_hid_set_report_cb(_: u8, _: u8, _: c_uint, leds: [*]const u8, length: u16) callconv(.c) void {
    if (length > 0) @atomicStore(bool, &caps_lock, leds[0] & 2 != 0, .monotonic);
}

export fn main() callconv(.c) c_int {
    bootsel_via_double_reset();
    _ = stdio_init_all();
    const has_led = status_led_init();

    var shown = false;
    var ticks: u32 = 0;
    while (true) {
        sleep_ms(10);
        const on = @atomicLoad(bool, &caps_lock, .monotonic);
        if (on != shown) {
            shown = on;
            if (has_led) _ = status_led_set_state(on);
            _ = printf("Caps Lock is %s\r\n", @as([*:0]const u8, if (on) "on" else "off"));
        }

        // This is only true while the board is connected to a computer.
        if (!tud_hid_ready()) continue;
        ticks +|= 1;
        // Give the computer 3 seconds. Then press the key every second, for 0.2 seconds.
        if (ticks < 300 or ticks >= 1300) continue;
        switch (ticks % 100) {
            0 => _ = tud_hid_keyboard_report(0, 0, &.{ 0x39, 0, 0, 0, 0, 0 }),
            20 => _ = tud_hid_keyboard_report(0, 0, null),
            else => {},
        }
    }
}
