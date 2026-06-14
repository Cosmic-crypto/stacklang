const std = @import("std");

pub const Return = struct {
    precomped: bool,
    precomped_data: ?[]const u8,
    lines_array: ?std.ArrayList([]const u8),
    pub fn getProgram(self: Return) [][]const u8 {
        return self.lines_array.?.items;
    }
    pub fn deinit(self: *Return, allocator: std.mem.Allocator) void {
        if (self.lines_array) |*arr| {
            for (arr.items) |line| {
                allocator.free(line);
            }
            arr.deinit(allocator);
        }
        if (self.precomped_data) |data| {
            allocator.free(data);
        }
    }
};

pub fn readlines(filename: []const u8, allocator: std.mem.Allocator) anyerror!std.ArrayList([]const u8) {
    const file: std.fs.File = try std.fs.cwd().openFile(filename, .{ .mode = .read_only });
    defer file.close();

    var reader = file.deprecatedReader();
    var line_buf: [4096]u8 = undefined;

    var lines: std.ArrayList([]const u8) = std.ArrayList([]const u8).initCapacity(allocator, 1) catch @panic("OOM");

    while (true) {
        const line = reader.readUntilDelimiter(&line_buf, '\n') catch break;
        if (line.len == 0) continue;
        const line_copy = try allocator.alloc(u8, line.len);
        std.mem.copyForwards(u8, line_copy, line);
        try lines.append(allocator, line_copy);
    }

    return lines;
}

pub fn read(filename: []const u8, allocator: std.mem.Allocator) anyerror!Return {
    const is_stl = filename.len >= 4 and std.mem.eql(u8, filename[filename.len - 4 ..], ".stl");
    const is_stlc = filename.len >= 5 and std.mem.eql(u8, filename[filename.len - 5 ..], ".stlc");
    if (!is_stl and !is_stlc) {
        std.log.err("Please make, the file end in: .stl", .{});
        return error.InvalidFileName;
    }

    const base_name = if (is_stlc)
        filename[0 .. filename.len - 5]
    else
        filename[0 .. filename.len - 4];
    const comp_filename = try std.fmt.allocPrint(allocator, "{s}.stlc", .{base_name});
    defer allocator.free(comp_filename);

    if (std.fs.cwd().openFile(comp_filename, .{})) |comp_file| {
        defer comp_file.close();
        const data = try comp_file.readToEndAlloc(allocator, std.math.maxInt(usize));
        return Return{
            .precomped = true,
            .precomped_data = data,
            .lines_array = null,
        };
    } else |_| {
        const program = try readlines(filename, allocator);
        return Return{
            .precomped = false,
            .precomped_data = null,
            .lines_array = program,
        };
    }
}

// ---- Tests ----

const testing = std.testing;


test "readlines reads file content" {
    // Create a temp file, read it, verify
    const tmp_name = "zig-cache-test-reader.stl";
    {
        var f = try std.fs.cwd().createFile(tmp_name, .{});
        defer f.close();
        try f.writeAll("Push, 1\nAdd\nPrint\n");
    }
    defer std.fs.cwd().deleteFile(tmp_name) catch {};

    var lines = try readlines(tmp_name, testing.allocator);
    defer {
        for (lines.items) |line| testing.allocator.free(line);
        lines.deinit(testing.allocator);
    }
    try testing.expectEqual(@as(usize, 3), lines.items.len);
    try testing.expectEqualStrings("Push, 1", lines.items[0]);
    try testing.expectEqualStrings("Add", lines.items[1]);
    try testing.expectEqualStrings("Print", lines.items[2]);
}

test "read returns precomped when .stlc exists" {
    const stl_name = "zig-cache-test-precomp.stl";
    const stlc_name = "zig-cache-test-precomp.stlc";
    {
        var f = try std.fs.cwd().createFile(stl_name, .{});
        defer f.close();
        try f.writeAll("Push, 1\n");
    }
    {
        var f = try std.fs.cwd().createFile(stlc_name, .{});
        defer f.close();
        try f.writeAll("\x0b\x07\x00\x00\x00");
    }
    defer std.fs.cwd().deleteFile(stl_name) catch {};
    defer std.fs.cwd().deleteFile(stlc_name) catch {};

    var ret = try read(stl_name, testing.allocator);
    defer ret.deinit(testing.allocator);
    try testing.expect(ret.precomped);
    try testing.expect(ret.precomped_data != null);
    try testing.expectEqual(@as(usize, 5), ret.precomped_data.?.len);
}

test "Return.deinit frees all memory" {
    var ret = Return{
        .precomped = false,
        .precomped_data = null,
        .lines_array = null,
    };
    ret.deinit(testing.allocator); // should not panic
}
