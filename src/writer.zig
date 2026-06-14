const std = @import("std");

pub fn writeCompiled(filename_: []const u8, compedprog: []const u8, allocator: std.mem.Allocator) !void {
    const base_name = if (filename_.len >= 4 and std.mem.eql(u8, filename_[filename_.len - 4 ..], ".stl"))
        filename_[0 .. filename_.len - 4]
    else if (filename_.len >= 5 and std.mem.eql(u8, filename_[filename_.len - 5 ..], ".stlc"))
        filename_[0 .. filename_.len - 5]
    else
        filename_;
    const filename = try std.fmt.allocPrint(allocator, "{s}.stlc", .{base_name});
    defer allocator.free(filename);

    var file = try std.fs.cwd().createFile(filename, .{});
    defer file.close();

    try file.writeAll(compedprog);
}

// ---- Tests ----

const testing = std.testing;

test "writeCompiled creates .stlc from .stl filename" {
    const data = [_]u8{ 11, 42, 0, 0, 0, 5 }; // Push 42, Print
    try writeCompiled("zig-cache-test-writer.stl", &data, testing.allocator);
    defer std.fs.cwd().deleteFile("zig-cache-test-writer.stlc") catch {};

    const file = try std.fs.cwd().openFile("zig-cache-test-writer.stlc", .{});
    defer file.close();
    var buf: [6]u8 = undefined;
    const n = try file.readAll(&buf);
    try testing.expectEqual(@as(usize, 6), n);
    try testing.expectEqualSlices(u8, &data, &buf);
}

test "writeCompiled creates .stlc from .stlc filename" {
    const data = [_]u8{ 0, 1 }; // Add, Sub
    try writeCompiled("zig-cache-test-writer2.stlc", &data, testing.allocator);
    defer std.fs.cwd().deleteFile("zig-cache-test-writer2.stlc") catch {};

    const file = try std.fs.cwd().openFile("zig-cache-test-writer2.stlc", .{});
    defer file.close();
    var buf: [2]u8 = undefined;
    const n = try file.readAll(&buf);
    try testing.expectEqual(@as(usize, 2), n);
    try testing.expectEqualSlices(u8, &data, &buf);
}

test "writeCompiled with bare name appends .stlc" {
    const data = [_]u8{8}; // Dup
    try writeCompiled("zig-cache-test-writer3", &data, testing.allocator);
    defer std.fs.cwd().deleteFile("zig-cache-test-writer3.stlc") catch {};

    const file = try std.fs.cwd().openFile("zig-cache-test-writer3.stlc", .{});
    defer file.close();
    var buf: [1]u8 = undefined;
    _ = try file.readAll(&buf);
    try testing.expectEqual(@as(u8, 8), buf[0]);
}
