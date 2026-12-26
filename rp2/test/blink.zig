//! A small program that blinks the status LED and prints over USB. `pack chip` links it
//! for every board. It declares the SDK's functions itself, as any other language would.

extern fn stdio_init_all() callconv(.c) bool;
extern fn printf(format: [*:0]const u8, ...) callconv(.c) c_int;
extern fn sleep_ms(milliseconds: u32) callconv(.c) void;
extern fn status_led_init() callconv(.c) bool;
// This one is an inline function in the SDK.
extern fn status_led_set_state(on: bool) callconv(.c) bool;

export fn main() callconv(.c) c_int {
    _ = stdio_init_all();
    const has_led = status_led_init();
    var count: u32 = 0;
    while (true) : (count +%= 1) {
        if (has_led) _ = status_led_set_state(count % 2 == 0);
        _ = printf("Hello %u, %.3f\r\n", count, @as(f64, @floatFromInt(count)) / 3.0);
        sleep_ms(500);
    }
}
