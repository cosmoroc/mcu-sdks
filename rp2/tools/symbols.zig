//! The symbols of object files.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Symbol = struct {
    name: []const u8,
    /// The letter that `nm` prints. See its manual.
    kind: u8,
    value: u64,

    pub fn isDefined(self: Symbol) bool {
        return switch (self.kind) {
            'U', 'w', 'v' => false,
            else => true,
        };
    }

    /// Whether linking fails without a definition. Weak references can stay undefined.
    pub fn isRequired(self: Symbol) bool {
        return self.kind == 'U';
    }

    /// Whether linking fails if there is another definition of this kind.
    pub fn isStrong(self: Symbol) bool {
        return self.isDefined() and self.kind != 'W' and self.kind != 'V';
    }
};

/// The global symbols of one file.
pub const File = struct {
    path: []const u8,
    symbols: []const Symbol,
};

/// Parse the output of `nm --format=posix --extern-only`. With several files, a line such
/// as `path:` precedes the symbols of each.
pub fn parse(arena: Allocator, listing: []const u8) ![]const File {
    var files: std.ArrayList(File) = .empty;
    var symbols: std.ArrayList(Symbol) = .empty;
    var path: []const u8 = "";
    var lines = std.mem.splitScalar(u8, listing, '\n');
    while (lines.next()) |line| {
        if (line.len == 0) continue;
        if (line[line.len - 1] == ':') {
            if (path.len > 0) try files.append(arena, .{ .path = path, .symbols = try symbols.toOwnedSlice(arena) });
            path = line[0 .. line.len - 1];
            continue;
        }
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        const kind = fields.next() orelse return error.InvalidSymbolListing;
        const value = fields.next() orelse "0";
        try symbols.append(arena, .{
            .name = name,
            .kind = kind[0],
            .value = try std.fmt.parseInt(u64, value, 16),
        });
    }
    try files.append(arena, .{ .path = path, .symbols = try symbols.toOwnedSlice(arena) });
    return files.items;
}

test "symbols are grouped by file" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const files = try parse(arena_state.allocator(),
        \\a.o:
        \\main U
        \\maybe w
        \\start T 10 4
        \\
        \\b.o:
        \\size A 00200000
        \\
    );
    try std.testing.expectEqual(2, files.len);
    try std.testing.expectEqualStrings("a.o", files[0].path);
    try std.testing.expect(files[0].symbols[0].isRequired());
    try std.testing.expect(!files[0].symbols[1].isRequired() and !files[0].symbols[1].isDefined());
    try std.testing.expect(files[0].symbols[2].isStrong());
    try std.testing.expectEqual(0x200000, files[1].symbols[0].value);
}
