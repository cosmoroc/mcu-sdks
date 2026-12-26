//! Turns the compiled Pico SDK into the files of a release. The `justfile` runs this.
//!
//! pack capture <plan.json> <gcc> <arguments>...
//!     Record how GCC would link a program. CMake calls this in place of the linker.
//! pack chip <build-dir> <compiler-helpers.o> <c-functions.txt> <release-dir> <program.o>...
//!     Write the files for one chip and its boards, and link the programs for each board.
//! pack check <build-dir>
//!     Check that the files shared by all boards of a chip do not depend on the board.
//! pack release <sdk-dir> <version> <licenses-dir> <release-dir> <output.tar> <build-dir>...
//!     Add `boards.json`, `components.json`, and the licenses, and pack everything.

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    const command = if (args.len > 1) args[1] else "";
    const rest = args[@min(2, args.len)..];

    if (std.mem.eql(u8, command, "capture") and rest.len > 2) {
        try @import("gcc.zig").capture(arena, io, init.environ_map, rest[0], rest[1..]);
    } else if (std.mem.eql(u8, command, "chip") and rest.len > 4) {
        try @import("chip.zig").pack(arena, io, .{
            .build_dir = rest[0],
            .compiler_helpers = rest[1],
            .c_functions = rest[2],
            .release_dir = rest[3],
            .programs = rest[4..],
        });
    } else if (std.mem.eql(u8, command, "check") and rest.len == 1) {
        try @import("check.zig").check(init.gpa, arena, io, rest[0]);
    } else if (std.mem.eql(u8, command, "release") and rest.len > 5) {
        try @import("release.zig").write(arena, io, .{
            .sdk_dir = rest[0],
            .version = rest[1],
            .licenses_dir = rest[2],
            .release_dir = rest[3],
            .output = rest[4],
            .build_dirs = rest[5..],
        });
    } else {
        std.debug.print("Usage: see tools/pack.zig\n", .{});
        return error.InvalidCommand;
    }
}

test {
    _ = @import("check.zig");
    _ = @import("chip.zig");
    _ = @import("gcc.zig");
    _ = @import("symbols.zig");
}
