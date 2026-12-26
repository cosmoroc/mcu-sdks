//! Finds out what GCC would link, and with which options.

const std = @import("std");
const process = @import("process.zig");
const Io = std.Io;
const cwd = Io.Dir.cwd();
const Allocator = std.mem.Allocator;

/// The linker command that `capture` recorded.
const Plan = struct {
    /// The GCC executable.
    driver: []const u8,
    /// The arguments GCC would pass to its linker.
    arguments: []const []const u8,
};

pub fn capture(
    arena: Allocator,
    io: Io,
    env: *std.process.Environ.Map,
    plan_path: []const u8,
    command: []const []const u8,
) !void {
    // With -###, GCC prints the commands it would run. By then it has expanded its
    // multilib paths and implicit libraries.
    const dry_run = try std.mem.concat(arena, []const u8, &.{ &.{ command[0], "-###" }, command[1..] });
    try env.put("LC_ALL", "C");
    const trace = try std.process.run(arena, io, .{ .argv = dry_run, .environ_map = env });
    var lines = std.mem.splitScalar(u8, trace.stderr, '\n');
    while (lines.next()) |line| {
        // collect2 is GCC's wrapper around the linker. Its path is quoted when needed.
        if (std.mem.find(u8, line, "/collect2 ") == null and
            std.mem.find(u8, line, "/collect2\" ") == null) continue;
        const collect2 = try process.splitCommand(arena, line);
        const plan: Plan = .{ .driver = command[0], .arguments = collect2[1..] };
        try cwd.writeFile(io, .{
            .sub_path = plan_path,
            .data = try std.json.Stringify.valueAlloc(arena, plan, .{}),
        });
        // CMake expects the program.
        for (command[0 .. command.len - 1], command[1..]) |option, path| {
            if (std.mem.eql(u8, option, "-o")) try cwd.writeFile(io, .{ .sub_path = path, .data = "" });
        }
        return;
    }
    std.debug.print("GCC did not report its linker command:\n{s}", .{trace.stderr});
    return error.MissingLinkCommand;
}

/// Options that do not change the program, or that every consumer uses anyway.
const harmless_options = [_][]const u8{
    "-X",    "--build-id=none", "--gc-sections", "--no-warn-rwx-segments", "--start-group", "--end-group",
    // `compiler_helpers.zig` takes its place.
    "-lgcc",
    // The SDK has its own `new` and `delete`, and nothing else uses this library.
    "-lstdc++",
};
const harmless_prefixes = [_][]const u8{ "-L", "-Map=", "-plugin-opt=", "--sysroot=" };

/// What the linker command contains.
pub const Inputs = struct {
    /// The GCC executable, which locates the other tools of its toolchain.
    driver: []const u8,
    objects: std.ArrayList([]const u8) = .empty,
    libraries: std.ArrayList([]const u8) = .empty,
    scripts: std.ArrayList([]const u8) = .empty,
    /// The `-L` directories, which hold libraries and the files that scripts include.
    search_dirs: std.ArrayList([]const u8) = .empty,
    /// The `--wrap` options. Each replaces a function of the C library with the SDK's.
    wraps: std.ArrayList([]const u8) = .empty,
    /// The `-m` option, which selects the CPU architecture.
    emulation: []const u8 = "",

    /// `build` is the CMake build directory. Relative paths in the command start there.
    pub fn read(arena: Allocator, io: Io, build: []const u8) !Inputs {
        const path = try std.fs.path.join(arena, &.{ build, "link.json" });
        const json = try cwd.readFileAlloc(io, path, arena, .limited(1024 * 1024));
        const plan = try std.json.parseFromSliceLeaky(Plan, arena, json, .{});
        const args = plan.arguments;
        var self: Inputs = .{ .driver = plan.driver };

        // Libraries can precede the -L option that locates them.
        for (args) |arg| {
            const dir = std.mem.cutPrefix(u8, arg, "-L") orelse continue;
            try self.search_dirs.append(arena, try resolve(arena, build, dir));
        }

        var i: usize = 0;
        while (i < args.len) : (i += 1) {
            const arg = args[i];
            if (isOneOf(arg, &.{ "-o", "-T", "-Map", "-plugin" })) {
                i += 1;
                if (i == args.len) return error.InvalidLinkCommand;
                if (std.mem.eql(u8, arg, "-T")) try self.scripts.append(arena, try resolve(arena, build, args[i]));
            } else if (std.mem.cutPrefix(u8, arg, "--script=")) |script| {
                try self.scripts.append(arena, try resolve(arena, build, script));
            } else if (std.mem.startsWith(u8, arg, "--wrap=")) {
                try self.wraps.append(arena, arg);
            } else if (std.mem.startsWith(u8, arg, "-m")) {
                self.emulation = arg;
            } else if (isOneOf(arg, &harmless_options) or startsWithOneOf(arg, &harmless_prefixes)) {
                continue;
            } else if (std.mem.cutPrefix(u8, arg, "-l")) |library| {
                const name = std.mem.cutPrefix(u8, library, ":") orelse
                    try std.fmt.allocPrint(arena, "lib{s}.a", .{library});
                try self.libraries.append(arena, try self.findFile(arena, io, name));
            } else if (arg.len > 0 and arg[0] != '-' and
                isOneOf(std.fs.path.extension(arg), &.{ ".a", ".o" }))
            {
                try self.objects.append(arena, try resolve(arena, build, arg));
            } else if (std.mem.eql(u8, arg, "-z") and i + 1 < args.len and
                std.mem.eql(u8, args[i + 1], "max-page-size=4096"))
            {
                // Page alignment only affects how the ELF file is laid out on disk.
                i += 1;
            } else {
                // Any other option would be lost, since it is not in any file.
                std.debug.print("Unsupported linker argument: {s}\n", .{arg});
                return error.UnsupportedLinkerArgument;
            }
        }
        return self;
    }

    pub fn isRiscv(self: Inputs) bool {
        return std.mem.eql(u8, self.emulation, "-melf32lriscv");
    }

    /// Run a program of GCC's toolchain, such as `nm`.
    pub fn runTool(self: Inputs, arena: Allocator, io: Io, name: []const u8, args: []const []const u8) ![]const u8 {
        const option = try std.fmt.allocPrint(arena, "-print-prog-name={s}", .{name});
        const path = std.mem.trim(u8, try process.run(arena, io, &.{ self.driver, option }), " \r\n");
        return process.run(arena, io, try std.mem.concat(arena, []const u8, &.{ &.{path}, args }));
    }

    /// The linker script, with the contents of other files in place of `INCLUDE` lines.
    pub fn readScript(self: Inputs, arena: Allocator, io: Io) ![]const u8 {
        var script: Io.Writer.Allocating = .init(arena);
        for (self.scripts.items) |path| try self.expandScript(arena, io, &script.writer, path);
        return script.written();
    }

    fn expandScript(self: Inputs, arena: Allocator, io: Io, writer: *Io.Writer, path: []const u8) !void {
        const source = try cwd.readFileAlloc(io, path, arena, .limited(1024 * 1024));
        var lines = std.mem.splitScalar(u8, source, '\n');
        while (lines.next()) |line| {
            if (includedFile(line)) |name| {
                try self.expandScript(arena, io, writer, try self.findFile(arena, io, name));
            } else {
                try writer.print("{s}\n", .{line});
            }
        }
    }

    fn findFile(self: Inputs, arena: Allocator, io: Io, name: []const u8) ![]const u8 {
        for (self.search_dirs.items) |dir| {
            const path = try std.fs.path.join(arena, &.{ dir, name });
            cwd.access(io, path, .{}) catch |err| switch (err) {
                error.FileNotFound => continue,
                else => return err,
            };
            return path;
        }
        std.debug.print("GCC would link {s}, which was not found\n", .{name});
        return error.LinkInputNotFound;
    }
};

fn resolve(arena: Allocator, build: []const u8, path: []const u8) ![]const u8 {
    if (std.fs.path.isAbsolute(path)) return path;
    return std.fs.path.join(arena, &.{ build, path });
}

/// The file named by an `INCLUDE` line of a linker script.
fn includedFile(line: []const u8) ?[]const u8 {
    const rest = std.mem.cutPrefix(u8, std.mem.trim(u8, line, " \t\r"), "INCLUDE ") orelse return null;
    return std.mem.trim(u8, rest, " \t\";");
}

fn isOneOf(value: []const u8, options: []const []const u8) bool {
    for (options) |option| if (std.mem.eql(u8, value, option)) return true;
    return false;
}

fn startsWithOneOf(value: []const u8, prefixes: []const []const u8) bool {
    for (prefixes) |prefix| if (std.mem.startsWith(u8, value, prefix)) return true;
    return false;
}

test "include lines of linker scripts name a file" {
    try std.testing.expectEqualStrings("memmap.ld", includedFile("  INCLUDE \"memmap.ld\"\r").?);
    try std.testing.expectEqualStrings("a.incl", includedFile("INCLUDE a.incl;").?);
    try std.testing.expectEqual(null, includedFile("/* INCLUDE a.incl */"));
}

test {
    _ = process;
}
