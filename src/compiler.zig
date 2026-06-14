const std = @import("std");
const vm = @import("vm.zig");
const reader = @import("reader.zig");
const writer = @import("writer.zig");
const parser = @import("parser.zig");
const utils = @import("utils.zig");

pub fn compile(filename: []const u8, gpa: std.mem.Allocator) !void {
    var reader_ret: reader.Return = try reader.read(filename, gpa);

    if (reader_ret.precomped) {
        const program = try deserialize(reader_ret.precomped_data.?, gpa);
        var vm_instance: vm.VM = vm.VM.init(gpa);
        vm_instance.run(program);
        reader_ret.deinit(gpa);
        return;
    }

    const lines = reader_ret.getProgram();

    defer reader_ret.deinit(gpa);

    var compiled_program: std.ArrayList(u8) = try std.ArrayList(u8).initCapacity(gpa, 0);
    var error_lines: std.ArrayList(usize) = try std.ArrayList(usize).initCapacity(gpa, 0);

    defer compiled_program.deinit(gpa);
    defer error_lines.deinit(gpa);

    // parse line by line
    for (lines, 0..) |line, line_idx_| {
        const line_idx: usize = line_idx_ + 1;

        const parsed: ?parser.ParsedLine = try parser.parseLine(line);
        const parsed_line: parser.ParsedLine = parsed orelse continue;
        const cmd: []const u8 = parsed_line.cmd;
        const val: ?[]const u8 = parsed_line.val;

        if (std.mem.eql(u8, cmd, "EnabDefPop")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.EnabDefPop));
        } else if (std.mem.eql(u8, cmd, "Push")) {
            const v = parseValInt(i32, val, &error_lines, line_idx, gpa) orelse continue;
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Push));
            try writeInt(&compiled_program, v, gpa);
        } else if (std.mem.eql(u8, cmd, "Add")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Add));
        } else if (std.mem.eql(u8, cmd, "Sub")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Sub));
        } else if (std.mem.eql(u8, cmd, "Mul")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Mul));
        } else if (std.mem.eql(u8, cmd, "Div")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Div));
        } else if (std.mem.eql(u8, cmd, "Pow")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Pow));
        } else if (std.mem.eql(u8, cmd, "Print")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Print));
        } else if (std.mem.eql(u8, cmd, "PrintAll")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.PrintAll));
        } else if (std.mem.eql(u8, cmd, "PrintIdx")) {
            const v = parseValInt(usize, val, &error_lines, line_idx, gpa) orelse continue;
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.PrintIdx));
            try writeInt(&compiled_program, v, gpa);
        } else if (std.mem.eql(u8, cmd, "Dup")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Dup));
        } else if (std.mem.eql(u8, cmd, "Pop")) {
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Pop));
        } else if (std.mem.eql(u8, cmd, "PopIdx")) {
            const idx = parseValInt(usize, val, &error_lines, line_idx, gpa) orelse continue;
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.PopIdx));
            try writeInt(&compiled_program, idx, gpa);
        } else if (std.mem.eql(u8, cmd, "Jmp")) {
            const idx = parseValInt(usize, val, &error_lines, line_idx, gpa) orelse continue;
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.Jmp));
            try writeInt(&compiled_program, idx, gpa);
        } else if (std.mem.eql(u8, cmd, "JmpIfZ")) {
            const idx = parseValInt(usize, val, &error_lines, line_idx, gpa) orelse continue;
            try compiled_program.append(gpa, @intFromEnum(vm.Instr.JmpIfZ));
            try writeInt(&compiled_program, idx, gpa);
        } else {
            try error_lines.append(gpa, line_idx);
        }
    }

    if (error_lines.items.len != 0) {
        for (error_lines.items) |line| std.log.err("Error at line: {}", .{line});
        return error.InvalidSyntax;
    }

    try writer.writeCompiled(filename, compiled_program.items, gpa);
}

/// Parses val as an integer of type T, recording an error if val is missing or unparsable.
/// Returns null on failure so the caller can `continue`.
fn parseValInt(
    comptime T: type,
    val: ?[]const u8,
    error_lines: *std.ArrayList(usize),
    line_idx: usize,
    gpa: std.mem.Allocator,
) ?T {
    const vstr: []const u8 = val orelse {
        error_lines.append(gpa, line_idx) catch @panic("OOM");
        return null;
    };
    return std.fmt.parseInt(T, vstr, 10) catch {
        error_lines.append(gpa, line_idx) catch @panic("OOM");
        return null;
    };
}

fn writeInt(list: *std.ArrayList(u8), value: anytype, gpa: std.mem.Allocator) !void {
    const T = @TypeOf(value);
    switch (T) {
        i32 => {
            var v = value;
            const bytes = std.mem.asBytes(&v);
            try list.appendSlice(gpa, bytes);
        },
        usize => {
            var v = value;
            const bytes = std.mem.asBytes(&v);
            try list.appendSlice(gpa, bytes);
        },
        else => @compileError("unsupported type"),
    }
}

fn deserialize(data: []const u8, gpa: std.mem.Allocator) ![]vm.Instr {
    var program = std.ArrayList(vm.Instr).initCapacity(gpa, 0) catch @panic("OOM");
    var i: usize = 0;
    while (i < data.len) {
        const tag = data[i];
        i += 1;
        switch (tag) {
            0 => try program.append(gpa, .Add),
            1 => try program.append(gpa, .Sub),
            2 => try program.append(gpa, .Mul),
            3 => try program.append(gpa, .Div),
            4 => try program.append(gpa, .Pow),
            5 => try program.append(gpa, .Print),
            6 => try program.append(gpa, .{ .PrintIdx = utils.readIntAdvance(usize, data, &i) }),
            7 => try program.append(gpa, .PrintAll),
            8 => try program.append(gpa, .Dup),
            9 => try program.append(gpa, .Pop),
            10 => try program.append(gpa, .{ .PopIdx = utils.readIntAdvance(usize, data, &i) }),
            11 => try program.append(gpa, .{ .Push = utils.readIntAdvance(i32, data, &i) }),
            12 => try program.append(gpa, .{ .Jmp = utils.readIntAdvance(usize, data, &i) }),
            13 => try program.append(gpa, .{ .JmpIfZ = utils.readIntAdvance(usize, data, &i) }),
            14 => try program.append(gpa, .EnabDefPop),
            else => return error.InvalidInstruction,
        }
    }
    return program.items;
}
