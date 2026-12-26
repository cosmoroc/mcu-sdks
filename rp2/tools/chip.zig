//! Packs the compiled SDK of one chip in one CPU mode:
//!
//! chips/<chip>/sdk.o        The SDK, the parts of the C library that programs can call,
//!                           and the helper functions that compiled code calls.
//! chips/<chip>/wifi.o       The driver of the wireless chip.
//! chips/<chip>/bluetooth.o  BTstack.
//! chips/<chip>/memmap.ld    The linker script, including the files it includes.
//! boards/<board>.o          The parts of all these that depend on the board.
//!
//! A program links with these files and no options, since not every toolchain can pass
//! options to its linker. The effect of the SDK's own options is built into the files.

const std = @import("std");
const components = @import("components.zig");
const process = @import("process.zig");
const symbols = @import("symbols.zig");
const Inputs = @import("gcc.zig").Inputs;
const Io = std.Io;
const cwd = Io.Dir.cwd();
const Allocator = std.mem.Allocator;

pub const Options = struct {
    /// The CMake build directory. It also gets `metadata.json`, for `pack release`.
    build_dir: []const u8,
    /// The object built from `compiler_helpers.zig`.
    compiler_helpers: []const u8,
    /// `c-functions.txt`.
    c_functions: []const u8,
    release_dir: []const u8,
    /// Compiled programs, to link with the files for each board.
    programs: []const []const u8,
};

/// `manifest.json`, which `boards.cmake` writes.
pub const Manifest = struct {
    chip: []const u8,
    sdk_version: []const u8,
    /// The files of the SDK that are compiled for each board.
    board_sources: []const []const u8,
    /// The objects of TinyUSB for programs that use other USB devices.
    usb_host: []const []const u8,
    boards: []const Board,

    pub const Board = struct {
        id: []const u8,
        maker: []const u8,
        name: []const u8,
        wireless: bool,
        /// The object built from `board_facts.c`.
        facts: []const u8,
        objects: []const []const u8,
    };

    pub fn read(arena: Allocator, io: Io, build_dir: []const u8) !Manifest {
        const path = try std.fs.path.join(arena, &.{ build_dir, "manifest.json" });
        const json = try cwd.readFileAlloc(io, path, arena, .limited(16 * 1024 * 1024));
        return std.json.parseFromSliceLeaky(Manifest, arena, json, .{});
    }

    /// Whether an object of the target `sdk` is compiled for each board instead.
    pub fn isBoardObject(self: Manifest, path: []const u8) bool {
        for (self.board_sources) |source| if (std.mem.find(u8, path, source) != null) return true;
        // The SDK generates this file.
        return std.mem.find(u8, path, "bs2_default") != null;
    }
};

/// What `pack release` needs to know about a chip and its boards.
pub const Metadata = struct {
    chip: []const u8,
    sdk_version: []const u8,
    boards: []const Board,
    /// The global symbols that come from each component.
    symbols: std.json.ArrayHashMap([]const []const u8),

    pub const Board = struct {
        id: []const u8,
        maker: []const u8,
        name: []const u8,
        wireless: bool,
        facts: []const Fact,
    };
    /// A symbol of `board_facts.c`, such as `led.gpio`.
    pub const Fact = struct { name: []const u8, value: u64 };
};

/// The file that an object of the target `sdk` goes into.
pub const Piece = enum {
    sdk,
    wifi,
    bluetooth,

    const bluetooth_sources = [_][]const u8{
        "/lib/btstack/", "/pico_btstack/", "/pico_cyw43_driver/btstack_",
    };
    const wifi_sources = [_][]const u8{
        "/lib/cyw43-driver/",    "/pico_cyw43_arch/",   "/pico_cyw43_driver/",
        "/src/wifi_functions.c", "/src/no_bluetooth.c",
    };

    pub fn of(object: []const u8) Piece {
        for (bluetooth_sources) |source| if (std.mem.find(u8, object, source) != null) return .bluetooth;
        for (wifi_sources) |source| if (std.mem.find(u8, object, source) != null) return .wifi;
        return .sdk;
    }
};

/// Section flags that LLD needs in order to place these RISC-V sections in RAM.
const riscv_section_flags = [_][]const u8{
    ".heap=alloc,load,data,contents",
    ".stack=alloc,load,data,contents",
    ".time_critical.hardware_exception=alloc,load,readonly,code,contents",
};

/// The functions of the Arm run-time ABI that are in the C library. Compiled code can call
/// them. The ABI's other functions are among the compiler helpers.
const arm_memory_functions = [_][]const u8{
    "__aeabi_memclr",  "__aeabi_memclr4",  "__aeabi_memclr8",
    "__aeabi_memcpy",  "__aeabi_memcpy4",  "__aeabi_memcpy8",
    "__aeabi_memmove", "__aeabi_memmove4", "__aeabi_memmove8",
    "__aeabi_memset",  "__aeabi_memset4",  "__aeabi_memset8",
};

/// What a program supplies itself.
const program_functions = [_][]const u8{
    "main",
    // Only programs that use lwIP over a serial port (SLIP) need these.
    "sio_open",
    "sio_send",
    "sio_tryread",
    // TinyUSB calls these. Only programs that use the class in the name need them.
    "tud_dfu_download_cb",
    "tud_dfu_get_timeout_cb",
    "tud_dfu_manifest_cb",
    "tud_dfu_runtime_reboot_to_dfu_cb",
    "tud_hid_descriptor_report_cb",
    "tud_hid_get_report_cb",
    "tud_hid_set_report_cb",
    "tud_msc_capacity_cb",
    "tud_msc_inquiry_cb",
    "tud_msc_read10_cb",
    "tud_msc_scsi_cb",
    "tud_msc_test_unit_ready_cb",
    "tud_msc_write10_cb",
    "tud_network_recv_cb",
    "tud_network_xmit_cb",
    "tuh_hid_report_received_cb",
};

/// What a program can replace, to be another USB device than a serial port.
const replaceable_functions = [_][]const u8{
    "tud_descriptor_configuration_cb",
    "tud_descriptor_device_cb",
    "tud_descriptor_string_cb",
};

const NameSet = std.StringArrayHashMapUnmanaged(void);

pub fn pack(arena: Allocator, io: Io, options: Options) !void {
    const manifest: Manifest = try .read(arena, io, options.build_dir);
    const inputs: Inputs = try .read(arena, io, options.build_dir);
    const packer: Packer = .{
        .arena = arena,
        .io = io,
        .inputs = inputs,
        .scratch = try std.fs.path.join(arena, &.{ options.build_dir, "pack" }),
        .chip_dir = try std.fs.path.join(arena, &.{ options.release_dir, "chips", manifest.chip }),
        .boards_dir = try std.fs.path.join(arena, &.{ options.release_dir, "boards" }),
        .suffix = if (std.mem.findScalar(u8, manifest.chip, '-')) |dash| manifest.chip[dash..] else "",
    };
    for ([_][]const u8{ packer.scratch, packer.chip_dir, packer.boards_dir }) |dir| try cwd.createDirPath(io, dir);

    var objects: std.EnumArray(Piece, std.ArrayList([]const u8)) = .initFill(.empty);
    for (inputs.objects.items) |object| {
        if (manifest.isBoardObject(object)) continue;
        try objects.getPtr(Piece.of(object)).append(arena, object);
    }
    const usb_host = try packer.writeUsbHost(manifest.usb_host, objects.get(.sdk).items);
    try objects.getPtr(.sdk).append(arena, usb_host);

    // `sdk.o` comes last, since it has whatever the other files need from the C library.
    const wifi = try packer.write(try packer.chipFile("wifi.o"), objects.get(.wifi).items);
    const bluetooth = try packer.write(try packer.chipFile("bluetooth.o"), objects.get(.bluetooth).items);
    var needed: NameSet = .empty;
    for ([_][]const symbols.Symbol{ wifi, bluetooth }) |file| try addUndefined(arena, &needed, file);
    const boards = try arena.alloc([]const symbols.Symbol, manifest.boards.len);
    for (manifest.boards, boards) |board, *file| {
        file.* = try packer.write(try packer.boardFile(board.id), board.objects);
        try addUndefined(arena, &needed, file.*);
    }
    const sdk = try packer.writeSdk(objects.get(.sdk).items, options, needed.keys());

    const script = try inputs.readScript(arena, io);
    try cwd.writeFile(io, .{ .sub_path = try packer.chipFile("memmap.ld"), .data = script });

    const script_symbols = try scriptSymbols(arena, script);
    for (manifest.boards, boards) |board, file| {
        errdefer std.debug.print("The files for {s} do not fit together\n", .{board.id});
        if (board.wireless) {
            try checkSymbols(arena, script_symbols, &.{ sdk.symbols, file, wifi });
            try checkSymbols(arena, script_symbols, &.{ sdk.symbols, file, wifi, bluetooth });
        } else {
            try checkSymbols(arena, script_symbols, &.{ sdk.symbols, file });
        }
        for (options.programs) |program| try packer.link(board, program);
    }

    const metadata: Metadata = .{
        .chip = manifest.chip,
        .sdk_version = manifest.sdk_version,
        .boards = try packer.readFacts(manifest.boards),
        .symbols = try packer.attribute(sdk, manifest),
    };
    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(arena, &.{ options.build_dir, "metadata.json" }),
        .data = try std.json.Stringify.valueAlloc(arena, metadata, .{}),
    });
    std.debug.print("Packed {s} and its {d} boards\n", .{ manifest.chip, manifest.boards.len });
}

const Packer = struct {
    arena: Allocator,
    io: Io,
    inputs: Inputs,
    /// A directory for intermediate files.
    scratch: []const u8,
    chip_dir: []const u8,
    boards_dir: []const u8,
    /// The end of the chip's name, such as `-riscv`, if it has several CPU modes.
    suffix: []const u8,

    fn chipFile(self: Packer, name: []const u8) ![]const u8 {
        return std.fs.path.join(self.arena, &.{ self.chip_dir, name });
    }

    fn boardFile(self: Packer, id: []const u8) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "{s}/{s}{s}.o", .{ self.boards_dir, id, self.suffix });
    }

    /// Merge objects into one file, and return its symbols.
    fn write(self: Packer, output: []const u8, objects: []const []const u8) ![]const symbols.Symbol {
        const merged = try self.merge(objects);
        const result = try self.finish(merged, output, &.{});
        for (result) |symbol| {
            // Only `writeSdk` handles these.
            if (symbol.isDefined() and std.mem.startsWith(u8, symbol.name, "__wrap_")) {
                std.debug.print("{s} replaces {s}\n", .{ output, symbol.name });
                return error.UnexpectedWrapper;
            }
        }
        return result;
    }

    const Sdk = struct {
        symbols: []const symbols.Symbol,
        /// The compiler helpers.
        helpers: NameSet,
    };

    /// Write `sdk.o`, with the functions that `needed` and `c-functions.txt` list.
    fn writeSdk(self: Packer, objects: []const []const u8, options: Options, needed: []const []const u8) !Sdk {
        const arena = self.arena;
        const c_functions = try self.readCFunctions(options.c_functions);

        // What the SDK defines does not have to come from the C library.
        var own: NameSet = .empty;
        for (try self.listSymbols(objects)) |file| {
            for (file.symbols) |symbol| {
                if (!symbol.isDefined()) continue;
                try own.put(arena, std.mem.cutPrefix(u8, symbol.name, "__wrap_") orelse symbol.name, {});
            }
        }

        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(arena, self.inputs.wraps.items);
        try args.appendSlice(arena, objects);
        const helpers = try self.writeHelpers(options.compiler_helpers);
        try args.append(arena, helpers);
        for ([_][]const []const u8{ needed, c_functions }) |names| for (names) |name| {
            if (!own.contains(name)) try args.append(arena, try std.fmt.allocPrint(arena, "--undefined={s}", .{name}));
        };
        try args.append(arena, "--start-group");
        try args.appendSlice(arena, self.inputs.libraries.items);
        try args.append(arena, "--end-group");
        const merged = try self.merge(args.items);

        const wrapped = try wrappedNames(arena, (try self.listSymbols(&.{merged}))[0].symbols);
        const renames = try std.fs.path.join(arena, &.{ self.scratch, "renames" });
        try cwd.writeFile(self.io, .{ .sub_path = renames, .data = try wrapperRenames(arena, wrapped) });
        const result = try self.finish(merged, try self.chipFile("sdk.o"), &.{
            try std.fmt.allocPrint(arena, "--redefine-syms={s}", .{renames}),
        });

        const defined = try self.definedNames(try self.chipFile("sdk.o"));
        var missing = false;
        for (c_functions) |name| if (!defined.contains(name)) {
            std.debug.print("The C library has no {s}\n", .{name});
            missing = true;
        };
        if (missing) return error.MissingFunction;
        return .{ .symbols = result, .helpers = try self.definedNames(helpers) };
    }

    /// Write a copy of the compiler helpers without the functions that the SDK and the C
    /// library have optimized versions of.
    fn writeHelpers(self: Packer, helpers: []const u8) ![]const u8 {
        const listing = (try self.listSymbols(&.{helpers}))[0].symbols;
        return self.hide(helpers, try hiddenHelpers(self.arena, listing), "helpers.o");
    }

    /// Merge the version of TinyUSB for programs that use other USB devices. The functions
    /// that the version in `sdk` also has are only visible within the result.
    fn writeUsbHost(self: Packer, objects: []const []const u8, sdk: []const []const u8) ![]const u8 {
        const merged = try self.merge(objects);
        const listing = (try self.listSymbols(&.{merged}))[0].symbols;
        return self.hide(merged, try sharedNames(self.arena, listing, try self.listSymbols(sdk)), "usb-host.o");
    }

    /// Write a copy of an object in which other files cannot see the symbols on the lines of `names`.
    fn hide(self: Packer, object: []const u8, names: []const u8, output_name: []const u8) ![]const u8 {
        const arena = self.arena;
        const hidden = try std.fs.path.join(arena, &.{ self.scratch, "hidden" });
        try cwd.writeFile(self.io, .{ .sub_path = hidden, .data = names });
        const output = try std.fs.path.join(arena, &.{ self.scratch, output_name });
        const option = try std.fmt.allocPrint(arena, "--localize-symbols={s}", .{hidden});
        _ = try self.inputs.runTool(arena, self.io, "objcopy", &.{ option, object, output });
        return output;
    }

    fn readCFunctions(self: Packer, path: []const u8) ![]const []const u8 {
        const source = try cwd.readFileAlloc(self.io, path, self.arena, .limited(1024 * 1024));
        var names: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.splitScalar(u8, source, '\n');
        while (lines.next()) |line| {
            if (std.mem.startsWith(u8, line, "#")) continue;
            var words = std.mem.tokenizeScalar(u8, line, ' ');
            while (words.next()) |name| try names.append(self.arena, name);
        }
        if (!self.inputs.isRiscv()) try names.appendSlice(self.arena, &arm_memory_functions);
        return names.items;
    }

    fn merge(self: Packer, args: []const []const u8) ![]const u8 {
        const output = try std.fs.path.join(self.arena, &.{ self.scratch, "merged.o" });
        // Sections with the same name stay separate, so that unused ones can be removed.
        const options = [_][]const u8{
            "zig", "ld.lld", "-r", "--unique", "--strip-debug", self.inputs.emulation, "-o", output,
        };
        _ = try process.run(self.arena, self.io, try std.mem.concat(self.arena, []const u8, &.{ &options, args }));
        return output;
    }

    fn finish(
        self: Packer,
        merged: []const u8,
        output: []const u8,
        options: []const []const u8,
    ) ![]const symbols.Symbol {
        var args: std.ArrayList([]const u8) = .empty;
        try args.append(self.arena, "--strip-unneeded");
        for (replaceable_functions) |name| try args.appendSlice(self.arena, &.{ "--weaken-symbol", name });
        try args.appendSlice(self.arena, options);
        if (self.inputs.isRiscv()) for (riscv_section_flags) |flags| {
            try args.appendSlice(self.arena, &.{ "--set-section-flags", flags });
        };
        try args.appendSlice(self.arena, &.{ merged, output });
        _ = try self.inputs.runTool(self.arena, self.io, "objcopy", args.items);
        return (try self.listSymbols(&.{output}))[0].symbols;
    }

    fn listSymbols(self: Packer, objects: []const []const u8) ![]const symbols.File {
        const options = [_][]const u8{ "--format=posix", "--extern-only" };
        const args = try std.mem.concat(self.arena, []const u8, &.{ &options, objects });
        return symbols.parse(self.arena, try self.inputs.runTool(self.arena, self.io, "nm", args));
    }

    fn definedNames(self: Packer, object: []const u8) !NameSet {
        var names: NameSet = .empty;
        for ((try self.listSymbols(&.{object}))[0].symbols) |symbol| {
            if (symbol.isDefined()) try names.put(self.arena, symbol.name, {});
        }
        return names;
    }

    /// Link a program for a board the way consumers do.
    fn link(self: Packer, board: Manifest.Board, program: []const u8) !void {
        const arena = self.arena;
        const name = std.fs.path.stem(program);
        const elf = try std.fmt.allocPrint(arena, "{s}/{s}-{s}.elf", .{ self.scratch, board.id, name });
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(arena, &.{ "zig", "ld.lld", "--gc-sections", "-o", elf, program });
        try args.appendSlice(arena, &.{ try self.chipFile("sdk.o"), try self.boardFile(board.id) });
        if (board.wireless) try args.append(arena, try self.chipFile("wifi.o"));
        try args.append(arena, try self.chipFile("memmap.ld"));
        _ = try process.run(arena, self.io, args.items);
    }

    fn readFacts(self: Packer, boards: []const Manifest.Board) ![]const Metadata.Board {
        const result = try self.arena.alloc(Metadata.Board, boards.len);
        for (boards, result) |board, *entry| {
            var facts: std.ArrayList(Metadata.Fact) = .empty;
            for ((try self.listSymbols(&.{board.facts}))[0].symbols) |symbol| {
                const name = std.mem.cutPrefix(u8, symbol.name, "fact.") orelse continue;
                try facts.append(self.arena, .{ .name = name, .value = symbol.value });
            }
            entry.* = .{
                .id = board.id,
                .maker = board.maker,
                .name = board.name,
                .wireless = board.wireless,
                .facts = facts.items,
            };
        }
        return result;
    }

    /// Find out which component each symbol comes from.
    fn attribute(self: Packer, sdk: Sdk, manifest: Manifest) !std.json.ArrayHashMap([]const []const u8) {
        const arena = self.arena;
        var objects: std.ArrayList([]const u8) = .empty;
        try objects.appendSlice(arena, self.inputs.objects.items);
        try objects.appendSlice(arena, manifest.usb_host);
        for (manifest.boards) |board| try objects.appendSlice(arena, board.objects);
        var owners: std.StringArrayHashMapUnmanaged([]const u8) = .empty;
        for (try self.listSymbols(objects.items)) |file| {
            const id = components.ofObject(file.path).id;
            for (file.symbols) |symbol| {
                if (!symbol.isDefined()) continue;
                const name = std.mem.cutPrefix(u8, symbol.name, "__wrap_") orelse symbol.name;
                const entry = try owners.getOrPut(arena, name);
                // Some of our functions only stand in for those of another component.
                if (entry.found_existing and std.mem.eql(u8, id, components.mcu_sdks.id)) continue;
                entry.value_ptr.* = id;
            }
        }
        // What the SDK does not define comes from elsewhere.
        for (sdk.symbols) |symbol| {
            if (!symbol.isDefined()) continue;
            const entry = try owners.getOrPut(arena, symbol.name);
            if (entry.found_existing) continue;
            const name = std.mem.cutPrefix(u8, symbol.name, "__real_") orelse symbol.name;
            const other = if (sdk.helpers.contains(name)) components.compiler_rt else components.newlib;
            entry.value_ptr.* = other.id;
        }

        var result: std.json.ArrayHashMap([]const []const u8) = .{};
        for (components.all) |component| {
            var names: std.ArrayList([]const u8) = .empty;
            for (owners.keys(), owners.values()) |name, id| {
                if (std.mem.eql(u8, id, component.id)) try names.append(arena, name);
            }
            std.mem.sort([]const u8, names.items, {}, lessThan);
            if (names.items.len > 0) try result.map.put(arena, component.id, names.items);
        }
        return result;
    }
};

pub fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

fn addUndefined(arena: Allocator, names: *NameSet, file: []const symbols.Symbol) !void {
    for (file) |symbol| if (symbol.isRequired()) try names.put(arena, symbol.name, {});
}

/// Check that files need nothing else, and that no two define the same thing. A linker
/// would only notice what a program uses. If two files had a weak definition, their order
/// would decide which one a program gets.
fn checkSymbols(arena: Allocator, script: NameSet, files: []const []const symbols.Symbol) !void {
    var defined = try script.clone(arena);
    for (program_functions) |name| try defined.put(arena, name, {});
    var strong: NameSet = .empty;
    var weak: NameSet = .empty;
    var repeated: NameSet = .empty;
    var valid = true;
    for (files) |file| for (file) |symbol| {
        if (!symbol.isDefined()) continue;
        try defined.put(arena, symbol.name, {});
        if (symbol.isStrong()) {
            if (!(try strong.getOrPut(arena, symbol.name)).found_existing) continue;
            std.debug.print("Several files define {s}\n", .{symbol.name});
            valid = false;
        } else if ((try weak.getOrPut(arena, symbol.name)).found_existing) {
            try repeated.put(arena, symbol.name, {});
        }
    };
    for (repeated.keys()) |name| if (!strong.contains(name)) {
        std.debug.print("Several files have a weak definition of {s}\n", .{name});
        valid = false;
    };
    for (files) |file| for (file) |symbol| {
        if (symbol.isRequired() and !defined.contains(symbol.name)) {
            std.debug.print("No file defines {s}\n", .{symbol.name});
            valid = false;
        }
    };
    if (!valid) return error.SymbolsDoNotMatch;
}

/// The names that a linker script assigns to.
fn scriptSymbols(arena: Allocator, script: []const u8) !NameSet {
    var names: NameSet = .empty;
    var statements = std.mem.splitScalar(u8, script, '=');
    while (statements.next()) |before| {
        const text = std.mem.trimEnd(u8, before, " \t");
        var start = text.len;
        while (start > 0 and isSymbolCharacter(text[start - 1])) start -= 1;
        if (start < text.len) try names.put(arena, text[start..], {});
    }
    return names;
}

fn isSymbolCharacter(character: u8) bool {
    return std.ascii.isAlphanumeric(character) or character == '_' or character == '$';
}

/// Whether a function of Zig's compiler-rt is a compiler helper. The library also has C
/// functions such as `memcpy` and `sin`, and the memory functions of the Arm run-time ABI.
fn isHelper(name: []const u8) bool {
    return std.mem.startsWith(u8, name, "__") and !std.mem.startsWith(u8, name, "__aeabi_mem");
}

/// List the functions of Zig's compiler-rt that must not replace other versions.
fn hiddenHelpers(arena: Allocator, helpers: []const symbols.Symbol) ![]const u8 {
    var hidden: Io.Writer.Allocating = .init(arena);
    for (helpers) |symbol| {
        if (symbol.isDefined() and !isHelper(symbol.name)) try hidden.writer.print("{s}\n", .{symbol.name});
    }
    return hidden.written();
}

/// List the symbols that a file and any of `others` define.
fn sharedNames(arena: Allocator, file: []const symbols.Symbol, others: []const symbols.File) ![]const u8 {
    var defined: NameSet = .empty;
    for (others) |other| for (other.symbols) |symbol| {
        if (symbol.isDefined()) try defined.put(arena, symbol.name, {});
    };
    var shared: Io.Writer.Allocating = .init(arena);
    for (file) |symbol| {
        if (symbol.isDefined() and defined.contains(symbol.name)) try shared.writer.print("{s}\n", .{symbol.name});
    }
    return shared.written();
}

fn wrappedNames(arena: Allocator, merged: []const symbols.Symbol) ![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    for (merged) |symbol| {
        if (!symbol.isDefined()) continue;
        if (std.mem.cutPrefix(u8, symbol.name, "__wrap_")) |name| try names.append(arena, name);
    }
    return names.items;
}

/// List the renames, as `old new` lines, that make other files call the wrappers.
///
/// The SDK replaces functions with the linker's `--wrap` option. Merging applies it to
/// calls within `sdk.o`: the replacement of `f` is `__wrap_f`, and `f` is the original.
/// Other files are linked later, without the option. For their calls to reach the
/// replacement, that becomes `f` and the original becomes `__real_f`.
fn wrapperRenames(arena: Allocator, names: []const []const u8) ![]const u8 {
    var renames: Io.Writer.Allocating = .init(arena);
    for (names) |name| try renames.writer.print("__wrap_{s} {s}\n{s} __real_{s}\n", .{ name, name, name, name });
    return renames.written();
}

fn testSymbol(name: []const u8, kind: u8) symbols.Symbol {
    return .{ .name = name, .kind = kind, .value = 0 };
}

test "objects are sorted into pieces" {
    const object = "CMakeFiles/sdk.dir/x/pico-sdk/";
    try std.testing.expectEqual(.bluetooth, Piece.of(object ++ "src/rp2_common/pico_cyw43_driver/btstack_cyw43.c.o"));
    try std.testing.expectEqual(.wifi, Piece.of(object ++ "src/rp2_common/pico_cyw43_driver/cybt_shared_bus/cybt.c.o"));
    try std.testing.expectEqual(.wifi, Piece.of("build/CMakeFiles/sdk.dir/src/no_bluetooth.c.o"));
    try std.testing.expectEqual(.sdk, Piece.of(object ++ "lib/lwip/src/core/tcp.c.o"));
}

test "only compiler helpers stay visible" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const helpers = [_]symbols.Symbol{
        testSymbol("__aeabi_dadd", 'W'), testSymbol("__aeabi_memcpy4", 'W'), testSymbol("memcpy", 'W'),
        testSymbol("sinf", 'W'),         testSymbol("aligned_alloc", 'U'),
    };
    try std.testing.expectEqualStrings(
        "__aeabi_memcpy4\nmemcpy\nsinf\n",
        try hiddenHelpers(arena_state.allocator(), &helpers),
    );
}

test "only symbols that both define are shared" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const host = [_]symbols.Symbol{
        testSymbol("tusb_inited", 'T'), testSymbol("tuh_task_ext", 'T'), testSymbol("irq_set_enabled", 'U'),
    };
    const sdk = [_]symbols.File{
        .{ .path = "tusb.c.o", .symbols = &.{ testSymbol("tusb_inited", 'T'), testSymbol("tuh_task_ext", 'U') } },
        .{ .path = "irq.c.o", .symbols = &.{testSymbol("irq_set_enabled", 'T')} },
    };
    try std.testing.expectEqualStrings("tusb_inited\n", try sharedNames(arena_state.allocator(), &host, &sdk));
}

test "wrappers take the names of the functions they replace" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const names = try wrappedNames(arena, &.{
        testSymbol("__wrap_malloc", 'T'), testSymbol("malloc", 'T'),
        testSymbol("__wrap_absent", 'U'), testSymbol("main", 'T'),
    });
    try std.testing.expectEqualStrings("__wrap_malloc malloc\nmalloc __real_malloc\n", try wrapperRenames(arena, names));
}

test "linker scripts define what they assign to" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const names = try scriptSymbols(arena_state.allocator(), "PROVIDE(__end__ = .);\n  __global_pointer$=ABSOLUTE(.);\n. = ALIGN(4);");
    try std.testing.expectEqual(2, names.count());
    try std.testing.expect(names.contains("__end__") and names.contains("__global_pointer$"));
}

test "a set of files has to be complete" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const start = [_]symbols.Symbol{ testSymbol("start", 'T'), testSymbol("main", 'U'), testSymbol("extra", 'w') };
    try checkSymbols(arena, .empty, &.{&start});
    const default = [_]symbols.Symbol{testSymbol("start", 'W')};
    try checkSymbols(arena, .empty, &.{ &start, &default, &default });
}
