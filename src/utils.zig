const std = @import("std");

/// Strips the `.stl` or `.stlc` extension from a filename, returning the base name.
/// If neither extension matches, returns the original filename unchanged.
pub fn stripExtension(filename: []const u8) []const u8 {
    if (filename.len >= 5 and std.mem.eql(u8, filename[filename.len - 5 ..], ".stlc")) {
        return filename[0 .. filename.len - 5];
    }
    if (filename.len >= 4 and std.mem.eql(u8, filename[filename.len - 4 ..], ".stl")) {
        return filename[0 .. filename.len - 4];
    }
    return filename;
}

/// Builds the compiled filename (`<base>.stlc`) from any `.stl` or `.stlc` path.
pub fn compiledFilename(filename: []const u8, allocator: std.mem.Allocator) ![]const u8 {
    const base_name = stripExtension(filename);
    return std.fmt.allocPrint(allocator, "{s}.stlc", .{base_name});
}

/// Reads a little-endian integer of type `T` from `data[i..]`, advancing `i` by `@sizeOf(T)`.
pub fn readIntAdvance(comptime T: type, data: []const u8, i: *usize) T {
    const size = @sizeOf(T);
    var buf: [size]u8 = undefined;
    @memcpy(&buf, data[i.*..][0..size]);
    const v = std.mem.readInt(T, &buf, .little);
    i.* += size;
    return v;
}
