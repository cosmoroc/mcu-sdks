//! Adds the descriptions and licenses to the files from `pack chip`, and packs a release.

const std = @import("std");
const components = @import("components.zig");
const process = @import("process.zig");
const Metadata = @import("chip.zig").Metadata;
const lessThan = @import("chip.zig").lessThan;
const Io = std.Io;
const cwd = Io.Dir.cwd();
const Allocator = std.mem.Allocator;
const ObjectMap = std.json.ObjectMap;
const Value = std.json.Value;

pub const Options = struct {
    sdk_dir: []const u8,
    version: []const u8,
    /// The licenses that are not in the SDK.
    licenses_dir: []const u8,
    /// The directory that `pack chip` filled. The one it is in becomes the archive.
    release_dir: []const u8,
    output: []const u8,
    /// The CMake build directories, with `metadata.json`.
    build_dirs: []const []const u8,
};

/// What `boards.json` says about a chip, besides its files.
const Chip = struct {
    id: []const u8,
    name: []const u8,
    cpu: []const u8,
    /// The LLVM target and CPU that programs have to be compiled for.
    target: []const u8,
    target_cpu: []const u8,
    /// The boot ROM only accepts UF2 files with this family ID.
    uf2_family: []const u8,

    fn find(id: []const u8) !Chip {
        for (all) |chip| if (std.mem.eql(u8, chip.id, id)) return chip;
        return error.UnknownChip;
    }

    const all = [_]Chip{
        arm("rp2040", "RP2040", "thumbv6m-none-eabi", "cortex-m0plus", "0xe48bff56"),
        arm("rp2350a-arm", "RP2350A", "thumbv8m.main-none-eabi", "cortex-m33", "0xe48bff59"),
        riscv("rp2350a-riscv", "RP2350A"),
        arm("rp2350b-arm", "RP2350B", "thumbv8m.main-none-eabi", "cortex-m33", "0xe48bff59"),
        riscv("rp2350b-riscv", "RP2350B"),
    };

    fn arm(
        id: []const u8,
        name: []const u8,
        target: []const u8,
        target_cpu: []const u8,
        uf2_family: []const u8,
    ) Chip {
        return .{
            .id = id,
            .name = name,
            .cpu = "arm",
            .target = target,
            .target_cpu = target_cpu,
            .uf2_family = uf2_family,
        };
    }

    fn riscv(id: []const u8, name: []const u8) Chip {
        return .{
            .id = id,
            .name = name,
            .cpu = "riscv",
            .target = "riscv32-none-elf",
            .target_cpu = "rv32imac_zicsr_zifencei_zba_zbb_zbkb_zbs",
            .uf2_family = "0xe48bff5a",
        };
    }
};

pub fn write(arena: Allocator, io: Io, options: Options) !void {
    const chips = try arena.alloc(Metadata, options.build_dirs.len);
    for (options.build_dirs, chips) |build_dir, *chip| {
        const path = try std.fs.path.join(arena, &.{ build_dir, "metadata.json" });
        const json = try cwd.readFileAlloc(io, path, arena, .limited(64 * 1024 * 1024));
        chip.* = try std.json.parseFromSliceLeaky(Metadata, arena, json, .{});
    }

    const dir = try cwd.openDir(io, options.release_dir, .{});
    defer dir.close(io);
    try writeJson(arena, io, dir, "boards.json", try describeBoards(arena, chips));
    try writeJson(arena, io, dir, "components.json", try describeComponents(arena, io, options, chips));
    try copyLicenses(arena, io, options, dir);

    const root = std.fs.path.dirname(options.release_dir) orelse return error.InvalidReleaseDirectory;
    const root_dir = try cwd.openDir(io, root, .{ .iterate = true });
    defer root_dir.close(io);
    try root_dir.writeFile(io, .{
        .sub_path = "VERSION",
        .data = try std.fmt.allocPrint(arena, "{s}\n", .{options.version}),
    });
    try archive(arena, io, root_dir, std.fs.path.basename(root), options.output);
}

fn writeJson(arena: Allocator, io: Io, dir: Io.Dir, name: []const u8, value: ObjectMap) !void {
    const json = try std.json.Stringify.valueAlloc(arena, Value{ .object = value }, .{ .whitespace = .indent_2 });
    try dir.writeFile(io, .{ .sub_path = name, .data = try std.fmt.allocPrint(arena, "{s}\n", .{json}) });
}

fn describeBoards(arena: Allocator, metadata: []const Metadata) !ObjectMap {
    var chips: ObjectMap = .empty;
    var boards: ObjectMap = .empty;
    for (metadata) |entry| {
        const chip: Chip = try .find(entry.chip);
        const suffix = if (std.mem.findScalar(u8, chip.id, '-')) |dash| chip.id[dash..] else "";
        var description: ObjectMap = .empty;
        try putStrings(arena, &description, .{
            .name = chip.name,
            .cpu = chip.cpu,
            .target = chip.target,
            .target_cpu = chip.target_cpu,
            .uf2_family = chip.uf2_family,
        });
        try chips.put(arena, chip.id, .{ .object = description });

        for (entry.boards) |board| {
            const result = try boards.getOrPut(arena, board.id);
            if (!result.found_existing) result.value_ptr.* = .{ .object = try describeBoard(arena, chip, board) };
            const builds = &result.value_ptr.object.getPtr("builds").?.object;

            var build: ObjectMap = .empty;
            try build.put(arena, "chip", .{ .string = chip.id });
            var link: std.json.Array = .init(arena);
            const board_file = try std.fmt.allocPrint(arena, "boards/{s}{s}.o", .{ board.id, suffix });
            try link.append(.{ .string = try chipFile(arena, chip, "sdk.o") });
            try link.append(.{ .string = board_file });
            if (board.wireless) try link.append(.{ .string = try chipFile(arena, chip, "wifi.o") });
            try link.append(.{ .string = try chipFile(arena, chip, "memmap.ld") });
            try build.put(arena, "link", .{ .array = link });
            if (board.wireless) try build.put(arena, "bluetooth", .{ .string = try chipFile(arena, chip, "bluetooth.o") });
            try builds.put(arena, chip.cpu, .{ .object = build });
        }
    }
    boards.sort(struct {
        keys: []const []const u8,
        pub fn lessThan(self: @This(), a: usize, b: usize) bool {
            return std.mem.lessThan(u8, self.keys[a], self.keys[b]);
        }
    }{ .keys = boards.keys() });

    var result: ObjectMap = .empty;
    try result.put(arena, "sdk_version", .{ .string = metadata[0].sdk_version });
    try result.put(arena, "chips", .{ .object = chips });
    try result.put(arena, "boards", .{ .object = boards });
    return result;
}

fn chipFile(arena: Allocator, chip: Chip, name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "chips/{s}/{s}", .{ chip.id, name });
}

/// Describe a board, except for its builds.
fn describeBoard(arena: Allocator, chip: Chip, board: Metadata.Board) !ObjectMap {
    var result: ObjectMap = .empty;
    try putStrings(arena, &result, .{ .maker = board.maker, .name = board.name, .chip = chip.name });
    try result.put(arena, "wireless", .{ .bool = board.wireless });
    // Numbers of the board come before the details of its parts.
    for ([_]bool{ false, true }) |nested| for (board.facts) |fact| {
        const dot = std.mem.findScalar(u8, fact.name, '.');
        if ((dot != null) != nested) continue;
        const value: Value = if (std.mem.endsWith(u8, fact.name, "active_low"))
            .{ .bool = fact.value != 0 }
        else
            .{ .integer = @intCast(fact.value) };
        if (dot) |position| {
            const part = try result.getOrPutValue(arena, fact.name[0..position], .{ .object = .empty });
            try part.value_ptr.object.put(arena, fact.name[position + 1 ..], value);
        } else {
            try result.put(arena, fact.name, value);
        }
    };
    try result.put(arena, "builds", .{ .object = .empty });
    return result;
}

fn putStrings(arena: Allocator, object: *ObjectMap, strings: anytype) !void {
    inline for (comptime std.meta.fieldNames(@TypeOf(strings))) |name| {
        try object.put(arena, name, .{ .string = @field(strings, name) });
    }
}

/// Describe the components, and which symbols come from each. A list of what is in a
/// program can be made from this and the program's own symbols.
fn describeComponents(arena: Allocator, io: Io, options: Options, chips: []const Metadata) !ObjectMap {
    var list: ObjectMap = .empty;
    for (components.all) |component| {
        var entry: ObjectMap = .empty;
        try putStrings(arena, &entry, .{ .name = component.name, .license = component.license });
        if (try revision(arena, io, options, component, chips[0].sdk_version)) |version| {
            try entry.put(arena, "version", .{ .string = version });
        }
        try entry.put(arena, "license_file", .{ .string = try licensePath(arena, component) });
        try list.put(arena, component.id, .{ .object = entry });
    }

    var symbols: ObjectMap = .empty;
    for (chips) |chip| {
        var by_component: ObjectMap = .empty;
        for (chip.symbols.map.keys(), chip.symbols.map.values()) |id, names| {
            // One string is much shorter than an array here.
            try by_component.put(arena, id, .{ .string = try std.mem.join(arena, " ", names) });
        }
        try symbols.put(arena, chip.chip, .{ .object = by_component });
    }

    var result: ObjectMap = .empty;
    try result.put(arena, "components", .{ .object = list });
    try result.put(arena, "symbols", .{ .object = symbols });
    return result;
}

/// The version of a component, which is a Git commit for the submodules of the SDK.
fn revision(
    arena: Allocator,
    io: Io,
    options: Options,
    component: components.Component,
    sdk_version: []const u8,
) !?[]const u8 {
    if (std.mem.eql(u8, component.id, components.pico_sdk.id)) return sdk_version;
    if (std.mem.eql(u8, component.id, components.mcu_sdks.id)) return options.version;
    if (component.sources.len != 1) return null;
    const path = std.mem.trim(u8, component.sources[0], "/");
    if (std.mem.count(u8, path, "/") != 1 or !std.mem.startsWith(u8, path, "lib/")) return null;
    const dir = try std.fs.path.join(arena, &.{ options.sdk_dir, path });
    return std.mem.trim(u8, try process.run(arena, io, &.{ "git", "-C", dir, "rev-parse", "HEAD" }), "\n");
}

fn licensePath(arena: Allocator, component: components.Component) ![]const u8 {
    return std.fmt.allocPrint(arena, "licenses/{s}.txt", .{component.id});
}

fn copyLicenses(arena: Allocator, io: Io, options: Options, dir: Io.Dir) !void {
    for (components.all) |component| {
        const in_sdk = std.mem.findScalar(u8, component.license_file, '/') != null or
            std.mem.eql(u8, component.id, components.pico_sdk.id);
        const source = try std.fs.path.join(arena, &.{
            if (in_sdk) options.sdk_dir else options.licenses_dir, component.license_file,
        });
        try cwd.copyFile(source, dir, try licensePath(arena, component), io, .{ .make_path = true });
    }
}

/// Write a tar file that only depends on the contents of `dir`.
fn archive(arena: Allocator, io: Io, dir: Io.Dir, name: []const u8, output: []const u8) !void {
    var paths: std.ArrayList([]const u8) = .empty;
    var walker = try dir.walk(arena);
    while (try walker.next(io)) |entry| {
        if (entry.kind == .file) try paths.append(arena, try arena.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, paths.items, {}, lessThan);

    const file = try cwd.createFile(io, output, .{});
    defer file.close(io);
    var buffer: [64 * 1024]u8 = undefined;
    var file_writer = file.writerStreaming(io, &buffer);
    var tar: std.tar.Writer = .{ .underlying_writer = &file_writer.interface };
    for (paths.items) |path| {
        const contents = try dir.readFileAlloc(io, path, arena, .limited(256 * 1024 * 1024));
        const archive_path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ name, path });
        try tar.writeFileBytes(archive_path, contents, .{});
    }
    try tar.finishPedantically();
    try file_writer.interface.flush();
}
