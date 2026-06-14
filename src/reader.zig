const std = @import("std");

pub const ReaderError = error{
    InvalidFileName,
    OutOfMemory,
    IoError,
};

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
            arr.deinit();
        }
        if (self.precomped_data) |data| {
            allocator.free(data);
        }
    }
};

pub fn readlines(filename: []const u8, allocator: std.mem.Allocator) !std.ArrayList([]const u8) {
    const file: std.fs.File = std.fs.cwd().openFile(filename, .{ .mode = .read_only }) catch |err| {
        std.log.err("Failed to open file '{s}': {}", .{ filename, err });
        return error.IoError;
    };
    defer file.close();

    var buf_reader = std.io.bufferedReader(file.reader());
    var reader = buf_reader.reader();
    var line_buf: [4096]u8 = undefined;

    var lines = std.ArrayList([]const u8).init(allocator);

    while (true) {
        const line = reader.readUntilDelimiter(&line_buf, '\n') catch |err| switch (err) {
            error.EndOfStream => break,
            else => {
                std.log.err("I/O error while reading '{s}': {}", .{ filename, err });
                return error.IoError;
            },
        };
        if (line.len == 0) continue;
        const line_copy = allocator.alloc(u8, line.len) catch {
            return error.OutOfMemory;
        };
        std.mem.copyForwards(u8, line_copy, line);
        lines.append(line_copy) catch {
            allocator.free(line_copy);
            return error.OutOfMemory;
        };
    }

    return lines;
}

pub fn read(filename: []const u8, allocator: std.mem.Allocator) !Return {
    const is_stl = filename.len >= 4 and std.mem.eql(u8, filename[filename.len - 4 ..], ".stl");
    const is_stlc = filename.len >= 5 and std.mem.eql(u8, filename[filename.len - 5 ..], ".stlc");
    if (!is_stl and !is_stlc) {
        std.log.err("Invalid file extension: expected '.stl' or '.stlc', got '{s}'", .{filename});
        return error.InvalidFileName;
    }

    const base_name = if (is_stlc)
        filename[0 .. filename.len - 5]
    else
        filename[0 .. filename.len - 4];
    const comp_filename = std.fmt.allocPrint(allocator, "{s}.stlc", .{base_name}) catch {
        return error.OutOfMemory;
    };
    defer allocator.free(comp_filename);

    if (std.fs.cwd().openFile(comp_filename, .{})) |comp_file| {
        defer comp_file.close();
        const data = comp_file.readToEndAlloc(allocator, std.math.maxInt(usize)) catch |err| {
            std.log.err("Failed to read compiled file '{s}': {}", .{ comp_filename, err });
            return error.IoError;
        };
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
