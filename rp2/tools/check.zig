//! Checks that the files shared by all boards of a chip do not depend on the board.
//!
//! `boards.cmake` lists the files that do. If one were missing there, some boards would
//! silently get the settings of another. This compares the code of every other file for
//! all boards.

const std = @import("std");
const process = @import("process.zig");
const chip = @import("chip.zig");
const Io = std.Io;
const cwd = Io.Dir.cwd();
const Allocator = std.mem.Allocator;

/// An entry of CMake's `compile_commands.json`.
const CompileCommand = struct {
    command: []const u8,
    file: []const u8,
    output: []const u8,

    /// Whether the file is part of `sdk.o`, `wifi.o`, or `bluetooth.o`.
    fn isShared(self: CompileCommand, manifest: chip.Manifest) bool {
        return (std.mem.find(u8, self.output, "/CMakeFiles/sdk.dir/") != null or
            std.mem.find(u8, self.output, "/CMakeFiles/usb_host.dir/") != null) and
            !manifest.isBoardObject(self.output);
    }
};

/// The settings in the header of a board.
const Settings = std.StringArrayHashMapUnmanaged([]const u8);

const Checker = struct {
    gpa: Allocator,
    io: Io,
    build_dir: []const u8,
    boards: []const chip.Manifest.Board,
    /// The settings of each board, and of the one that the shared files are compiled for.
    settings: []const Settings,
    shared_settings: Settings,
    failed: std.atomic.Value(bool) = .init(false),

    /// Compare one file for all boards.
    fn checkFile(self: *Checker, entry: CompileCommand) Io.Cancelable!void {
        self.compare(entry) catch |err| {
            if (err == error.Canceled) return error.Canceled;
            std.debug.print("Could not check {s}: {t}\n", .{ entry.file, err });
            self.failed.store(true, .monotonic);
        };
    }

    fn compare(self: *Checker, entry: CompileCommand) !void {
        var arena_state: std.heap.ArenaAllocator = .init(self.gpa);
        defer arena_state.deinit();
        const arena = arena_state.allocator();
        const command = try process.splitCommand(arena, entry.command);
        const used = try self.compile(arena, command, null, &.{ "-E", "-dU" });

        // Boards that differ only in settings that the file does not use need no comparison,
        // and neither does more than one board with the same differences.
        var compared: std.StringHashMapUnmanaged(void) = .empty;
        for (self.boards, self.settings) |board, settings| {
            // Boards without the wireless chip do not use its driver.
            if (!board.wireless and chip.Piece.of(entry.output) != .sdk) continue;
            const difference = try differenceIn(arena, used, self.shared_settings, settings);
            if (difference.len == 0 or (try compared.getOrPut(arena, difference)).found_existing) continue;
            if (try self.isSame(arena, command, board.id)) continue;

            std.debug.print("{s} is different for {s}. List it in boards.cmake\n", .{ entry.file, board.id });
            self.failed.store(true, .monotonic);
            return;
        }
    }

    fn isSame(self: Checker, arena: Allocator, command: []const []const u8, board: []const u8) !bool {
        // Most of the time, a file only includes a header that mentions the setting.
        for ([_][]const []const u8{ &.{ "-E", "-P" }, &.{ "-S", "-g0" } }) |mode| {
            const shared = try self.compile(arena, command, null, mode);
            const for_board = try self.compile(arena, command, board, mode);
            if (isSameText(shared, for_board)) return true;
        }
        return false;
    }

    /// Run a compile command in another mode, and return its output. Without a board, it
    /// is the command that the shared files are compiled with.
    fn compile(
        self: Checker,
        arena: Allocator,
        command: []const []const u8,
        board: ?[]const u8,
        mode: []const []const u8,
    ) ![]const u8 {
        var args: std.ArrayList([]const u8) = .empty;
        try args.append(arena, command[0]);
        if (board) |id| {
            // This comes before the directory with the settings of the SDK's board.
            try args.append(arena, try std.fmt.allocPrint(arena, "-I{s}/board-config/{s}", .{ self.build_dir, id }));
        }
        var i: usize = 1;
        while (i < command.len) : (i += 1) {
            if (std.mem.eql(u8, command[i], "-c")) continue;
            if (std.mem.eql(u8, command[i], "-o")) {
                i += 1;
                continue;
            }
            const names_board = std.mem.startsWith(u8, command[i], "-DPICO_BOARD=");
            try args.append(arena, if (names_board and board != null)
                try std.fmt.allocPrint(arena, "-DPICO_BOARD=\"{s}\"", .{board.?})
            else
                command[i]);
        }
        try args.appendSlice(arena, mode);
        try args.appendSlice(arena, &.{ "-o", "-" });
        return process.run(arena, self.io, args.items);
    }

    /// Read the settings of a board, with the options of any C file.
    fn readSettings(self: Checker, arena: Allocator, command: []const []const u8, board: ?[]const u8) !Settings {
        const header = try std.fmt.allocPrint(arena, "{s}/board-config/settings.c", .{self.build_dir});
        try cwd.writeFile(self.io, .{ .sub_path = header, .data = "#include \"pico/config_autogen.h\"\n" });
        // The file to compile comes last.
        const with_header = try arena.dupe([]const u8, command);
        with_header[with_header.len - 1] = header;
        var settings: Settings = .empty;
        var lines = std.mem.splitScalar(u8, try self.compile(arena, with_header, board, &.{ "-E", "-dM" }), '\n');
        while (lines.next()) |line| {
            const definition = std.mem.cutPrefix(u8, line, "#define ") orelse continue;
            try settings.put(arena, macroName(definition), definition);
        }
        return settings;
    }
};

pub fn check(gpa: Allocator, arena: Allocator, io: Io, build_dir: []const u8) !void {
    const manifest: chip.Manifest = try .read(arena, io, build_dir);
    const path = try std.fs.path.join(arena, &.{ build_dir, "compile_commands.json" });
    const json = try cwd.readFileAlloc(io, path, arena, .limited(64 * 1024 * 1024));
    const commands = try std.json.parseFromSliceLeaky([]const CompileCommand, arena, json, .{
        .ignore_unknown_fields = true,
    });

    var checker: Checker = .{
        .gpa = gpa,
        .io = io,
        .build_dir = build_dir,
        .boards = manifest.boards,
        .settings = &.{},
        .shared_settings = .empty,
    };
    const c_file = for (commands) |entry| {
        if (entry.isShared(manifest) and std.mem.endsWith(u8, entry.file, ".c")) break entry;
    } else return error.NothingToCheck;
    const command = try process.splitCommand(arena, c_file.command);
    checker.shared_settings = try checker.readSettings(arena, command, null);
    const settings = try arena.alloc(Settings, manifest.boards.len);
    for (manifest.boards, settings) |board, *entry| entry.* = try checker.readSettings(arena, command, board.id);
    checker.settings = settings;

    var group: Io.Group = .init;
    defer group.cancel(io);
    var count: usize = 0;
    for (commands) |entry| {
        if (!entry.isShared(manifest)) continue;
        count += 1;
        group.async(io, Checker.checkFile, .{ &checker, entry });
    }
    try group.await(io);
    if (checker.failed.load(.monotonic)) return error.CheckFailed;
    std.debug.print("{s}: {d} files are the same for {d} boards\n", .{ manifest.chip, count, manifest.boards.len });
}

/// Describe how the settings that a file uses differ between two boards. Empty if they do
/// not. `used` is the output of GCC's `-dU` option for the board of `shared`. It has a
/// `#define` line for each macro that the file uses, and an `#undef` line for each one that
/// it only finds to be undefined.
fn differenceIn(arena: Allocator, used: []const u8, shared: Settings, other: Settings) ![]const u8 {
    var difference: Io.Writer.Allocating = .init(arena);
    var lines = std.mem.splitScalar(u8, used, '\n');
    while (lines.next()) |line| {
        const name = if (std.mem.cutPrefix(u8, line, "#define ")) |definition|
            macroName(definition)
        else if (std.mem.cutPrefix(u8, line, "#undef ")) |name| name: {
            // Headers check whether a setting exists before they define it.
            if (shared.contains(name)) continue;
            break :name name;
        } else continue;
        const before = shared.get(name) orelse "";
        const after = other.get(name) orelse "";
        if (!std.mem.eql(u8, before, after)) try difference.writer.print("{s}: {s}\n", .{ name, after });
    }
    return difference.written();
}

fn macroName(definition: []const u8) []const u8 {
    return definition[0 .. std.mem.findAny(u8, definition, " (") orelse definition.len];
}

/// Compare texts, except for empty lines.
fn isSameText(a: []const u8, b: []const u8) bool {
    var a_lines = std.mem.tokenizeScalar(u8, a, '\n');
    var b_lines = std.mem.tokenizeScalar(u8, b, '\n');
    while (a_lines.next()) |line| if (!std.mem.eql(u8, line, b_lines.next() orelse return false)) return false;
    return b_lines.next() == null;
}

test "only settings that a file uses make a difference" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var shared: Settings = .empty;
    try shared.put(arena, "LED", "LED 25");
    try shared.put(arena, "FLASH", "FLASH 2");
    var other: Settings = .empty;
    try other.put(arena, "LED", "LED 7");
    try other.put(arena, "FLASH", "FLASH 4");
    try other.put(arena, "RGB", "RGB 16");

    // The header of the board tests these before it defines them.
    const header = "#undef LED\n#undef FLASH\n";
    try std.testing.expectEqualStrings("", try differenceIn(arena, header ++ "int x;\n", shared, other));
    try std.testing.expectEqualStrings("LED: LED 7\n", try differenceIn(arena, header ++ "#define LED 25\n", shared, other));
    try std.testing.expectEqualStrings("RGB: RGB 16\n", try differenceIn(arena, header ++ "#undef RGB\n", shared, other));
}

test "empty lines make no difference" {
    try std.testing.expect(isSameText("a\n\nb\n", "\na\nb"));
    try std.testing.expect(!isSameText("a\nb", "a"));
    try std.testing.expect(!isSameText("a", "a\nb"));
}
