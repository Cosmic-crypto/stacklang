const std = @import("std");
const utils = @import("utils.zig");

pub fn writeCompiled(filename_: []const u8, compedprog: []const u8, allocator: std.mem.Allocator) !void {
    const filename = try utils.compiledFilename(filename_, allocator);
    defer allocator.free(filename);

    var file = try std.fs.cwd().createFile(filename, .{});
    defer file.close();

    try file.writeAll(compedprog);
}
