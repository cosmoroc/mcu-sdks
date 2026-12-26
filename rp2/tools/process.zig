//! Runs other programs.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

/// Run a command that has to succeed, and return what it printed on stdout.
pub fn run(allocator: Allocator, io: Io, argv: []const []const u8) ![]const u8 {
    const result = try std.process.run(allocator, io, .{ .argv = argv });
    if (result.term.success()) return result.stdout;
    std.debug.print("{s}{s}\n{s} failed: {f}\n", .{ result.stdout, result.stderr, argv[0], result.term });
    return error.CommandFailed;
}

/// Split a shell-quoted command without invoking a shell.
pub fn splitCommand(allocator: Allocator, line: []const u8) ![]const []const u8 {
    var result: std.ArrayList([]const u8) = .empty;
    var rest = std.mem.trimStart(u8, line, " \t");
    while (rest.len > 0) {
        var arg: std.ArrayList(u8) = .empty;
        var quote: ?u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            const ch = rest[i];
            if (ch == quote) {
                quote = null;
            } else if (ch == '\\' and quote != '\'') {
                i += 1;
                if (i == rest.len) return error.InvalidCommandLine;
                try arg.append(allocator, rest[i]);
            } else if (quote == null and (ch == '\'' or ch == '"')) {
                quote = ch;
            } else if (quote == null and (ch == ' ' or ch == '\t')) {
                break;
            } else {
                try arg.append(allocator, ch);
            }
        }
        if (quote != null) return error.InvalidCommandLine;
        try result.append(allocator, arg.items);
        rest = std.mem.trimStart(u8, rest[i..], " \t");
    }
    return result.items;
}

test "commands are split as in a shell" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const args = try splitCommand(
        arena,
        " \"/opt/arm gcc/collect2\" -o  out.elf '-Wl,a\\b' \"-DQ=\\\"x\\\"\" a\\ b \"\"",
    );
    const expected = [_][]const u8{
        "/opt/arm gcc/collect2", "-o", "out.elf", "-Wl,a\\b", "-DQ=\"x\"", "a b", "",
    };
    try std.testing.expectEqual(expected.len, args.len);
    for (expected, args) |want, got| try std.testing.expectEqualStrings(want, got);

    try std.testing.expectError(error.InvalidCommandLine, splitCommand(arena, "collect2 'open"));
    try std.testing.expectError(error.InvalidCommandLine, splitCommand(arena, "collect2 \\"));
}
