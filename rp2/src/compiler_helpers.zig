//! The functions that compilers call for operations the chip has no instruction for,
//! such as 64-bit division, and floating-point arithmetic in RISC-V mode.
//!
//! They come from Zig's compiler-rt, which `-fcompiler-rt` adds to this object. It takes
//! the place of GCC's libgcc. The two functions here are the only ones it lacks.

const builtin = @import("builtin");

comptime {
    if (builtin.cpu.arch.isArm()) {
        @export(&divisionByZero(i32), .{ .name = "__aeabi_idiv0" });
        @export(&divisionByZero(i64), .{ .name = "__aeabi_ldiv0" });
    }
}

/// The SDK's division functions for the RP2040 call these when the divisor is zero, and
/// return the result. As in libgcc, that is the value the SDK passes.
fn divisionByZero(comptime Int: type) fn (Int) callconv(.c) Int {
    return struct {
        fn function(quotient: Int) callconv(.c) Int {
            return quotient;
        }
    }.function;
}
