const std = @import("std");
const vm = @import("vm.zig");
const reader = @import("reader.zig");
const writer = @import("writer.zig");
const parser = @import("parser.zig");

const InstrTag = enum(u8) {
    Add = 0,
    Sub = 1,
    Mul = 2,
    Div = 3,
    Pow = 4,
    Print = 5,
    PrintIdx = 6,
    PrintAll = 7,
    Dup = 8,
    Pop = 9,
    PopIdx = 10,
    Push = 11,
    Jmp = 12,
    JmpIfZ = 13,
    EnabDefPop = 14,
};

const Operand = enum { none, int, idx };

const InstrMeta = struct {
    tag: InstrTag,
    operand: Operand,
};

const cmd_map = std.StaticStringMap(InstrMeta).initComptime(.{
    .{ "Add", InstrMeta{ .tag = .Add, .operand = .none } },
    .{ "Sub", InstrMeta{ .tag = .Sub, .operand = .none } },
    .{ "Mul", InstrMeta{ .tag = .Mul, .operand = .none } },
    .{ "Div", InstrMeta{ .tag = .Div, .operand = .none } },
    .{ "Pow", InstrMeta{ .tag = .Pow, .operand = .none } },
    .{ "Print", InstrMeta{ .tag = .Print, .operand = .none } },
    .{ "PrintIdx", InstrMeta{ .tag = .PrintIdx, .operand = .idx } },
    .{ "PrintAll", InstrMeta{ .tag = .PrintAll, .operand = .none } },
    .{ "Dup", InstrMeta{ .tag = .Dup, .operand = .none } },
    .{ "Pop", InstrMeta{ .tag = .Pop, .operand = .none } },
    .{ "PopIdx", InstrMeta{ .tag = .PopIdx, .operand = .idx } },
    .{ "Push", InstrMeta{ .tag = .Push, .operand = .int } },
    .{ "Jmp", InstrMeta{ .tag = .Jmp, .operand = .idx } },
    .{ "JmpIfZ", InstrMeta{ .tag = .JmpIfZ, .operand = .idx } },
    .{ "EnabDefPop", InstrMeta{ .tag = .EnabDefPop, .operand = .none } },
});

pub fn compile(filename: []const u8, gpa: std.mem.Allocator) !void {
    var reader_ret: reader.Return = try reader.read(filename, gpa);

    if (reader_ret.precomped) {
        var program = try deserialize(reader_ret.precomped_data.?, gpa);
        defer program.deinit(gpa);
        var vm_instance: vm.VM = vm.VM.init(gpa);
        defer vm_instance.deinit();
        vm_instance.run(program.items);
        reader_ret.deinit(gpa);
        return;
    }

    const lines = reader_ret.getProgram();

    defer reader_ret.deinit(gpa);

    // Pre-allocate with a reasonable estimate: ~5 bytes per instruction on average
    var compiled_program: std.ArrayList(u8) = try std.ArrayList(u8).initCapacity(gpa, lines.len * 5);
    var error_lines: std.ArrayList(usize) = try std.ArrayList(usize).initCapacity(gpa, 0);

    defer compiled_program.deinit(gpa);
    defer error_lines.deinit(gpa);

    for (lines, 0..) |line, line_idx_| {
        const line_idx: usize = line_idx_ + 1;

        const parsed: ?parser.ParsedLine = try parser.parseLine(line);
        const parsed_line: parser.ParsedLine = parsed orelse continue;
        const cmd: []const u8 = parsed_line.cmd;
        const val: ?[]const u8 = parsed_line.val;

        const meta = cmd_map.get(cmd) orelse {
            try error_lines.append(gpa, line_idx);
            continue;
        };

        switch (meta.operand) {
            .none => try compiled_program.append(gpa, @intFromEnum(meta.tag)),
            .int => {
                const vstr: []const u8 = val orelse {
                    try error_lines.append(gpa, line_idx);
                    continue;
                };
                const v: i32 = std.fmt.parseInt(i32, vstr, 10) catch {
                    try error_lines.append(gpa, line_idx);
                    continue;
                };
                try compiled_program.append(gpa, @intFromEnum(meta.tag));
                try appendBytes(&compiled_program, std.mem.asBytes(&v), gpa);
            },
            .idx => {
                const vstr: []const u8 = val orelse {
                    try error_lines.append(gpa, line_idx);
                    continue;
                };
                const v: usize = std.fmt.parseUnsigned(usize, vstr, 10) catch {
                    try error_lines.append(gpa, line_idx);
                    continue;
                };
                try compiled_program.append(gpa, @intFromEnum(meta.tag));
                try appendBytes(&compiled_program, std.mem.asBytes(&v), gpa);
            },
        }
    }

    if (error_lines.items.len != 0) {
        for (error_lines.items) |line| std.log.err("Error at line: {}", .{line});
        return error.InvalidSyntax;
    }

    const optimized = try optimizeBytecode(compiled_program.items, gpa);
    defer gpa.free(optimized);

    try writer.writeCompiled(filename, optimized, gpa);
}

fn appendBytes(list: *std.ArrayList(u8), bytes: []const u8, gpa: std.mem.Allocator) !void {
    try list.appendSlice(gpa, bytes);
}

// ---------------------------------------------------------------------------
// Peephole optimizer — works on the serialized bytecode stream
// ---------------------------------------------------------------------------
//
// Patterns recognised (applied repeatedly until no more changes):
//
//   Push <a>, Push <b>, <arith>  →  Push <a op b>
//       where <arith> is Add | Sub | Mul | Div | Pow
//
//   Push <x>, Pop               →  (eliminated)
//   Dup, Pop                    →  (eliminated)
//
// Because Jmp/JmpIfZ targets are *line-based* (resolved before this pass runs),
// and the optimizer only removes/replaces complete instruction groups without
// moving surviving instructions to different byte offsets, we rebuild the output
// into a fresh buffer whose length is ≤ the original.

fn optimizeBytecode(code: []const u8, gpa: std.mem.Allocator) ![]u8 {
    // First pass: decode into an intermediate instruction list so we can
    // reason about neighbouring instructions without parsing byte offsets.
    var instrs = std.ArrayList(SerInstr).initCapacity(gpa, code.len / 2) catch @panic("OOM");
    defer instrs.deinit(gpa);

    {
        var i: usize = 0;
        while (i < code.len) {
            const start = i;
            const tag: InstrTag = @enumFromInt(code[i]);
            i += 1;
            switch (tag) {
                .Push => {
                    var buf: [4]u8 = undefined;
                    @memcpy(&buf, code[i..][0..4]);
                    i += 4;
                    try instrs.append(gpa, .{ .tag = tag, .raw = code[start..i], .i32_val = std.mem.readInt(i32, &buf, .little) });
                },
                .PrintIdx, .PopIdx, .Jmp, .JmpIfZ => {
                    i += 8;
                    try instrs.append(gpa, .{ .tag = tag, .raw = code[start..i], .i32_val = null });
                },
                else => try instrs.append(gpa, .{ .tag = tag, .raw = code[start..i], .i32_val = null }),
            }
        }
    }

    // Peephole pass
    var changed = true;
    while (changed) {
        changed = false;
        var i: usize = 0;
        while (i < instrs.items.len) {
            // Push <a>, Push <b>, <arith>  →  Push (a op b)
            if (i + 2 < instrs.items.len and
                instrs.items[i].tag == .Push and
                instrs.items[i + 1].tag == .Push)
            {
                const arith_tag = instrs.items[i + 2].tag;
                const a = instrs.items[i].i32_val.?;
                const b = instrs.items[i + 1].i32_val.?;
                const folded: ?i32 = switch (arith_tag) {
                    .Add => a +% b,
                    .Sub => a -% b,
                    .Mul => a *% b,
                    .Div => if (b != 0) @divTrunc(a, b) else null,
                    .Pow => std.math.pow(i32, a, b),
                    else => null,
                };
                if (folded) |val| {
                    instrs.items[i] = makePushInstr(val);
                    _ = instrs.orderedRemove(i + 2);
                    _ = instrs.orderedRemove(i + 1);
                    changed = true;
                    continue;
                }
            }

            // Push <x>, Pop  →  (remove both)
            if (i + 1 < instrs.items.len and
                instrs.items[i].tag == .Push and
                instrs.items[i + 1].tag == .Pop)
            {
                _ = instrs.orderedRemove(i + 1);
                _ = instrs.orderedRemove(i);
                changed = true;
                continue;
            }

            // Dup, Pop  →  (remove both)
            if (i + 1 < instrs.items.len and
                instrs.items[i].tag == .Dup and
                instrs.items[i + 1].tag == .Pop)
            {
                _ = instrs.orderedRemove(i + 1);
                _ = instrs.orderedRemove(i);
                changed = true;
                continue;
            }

            i += 1;
        }
    }

    // Serialize back
    var out = try gpa.alloc(u8, code.len);
    var pos: usize = 0;
    for (instrs.items) |instr| {
        if (instr.i32_val != null and instr.tag == .Push) {
            // Rebuilt Push — write fresh bytes
            out[pos] = @intFromEnum(InstrTag.Push);
            pos += 1;
            const val = instr.i32_val.?;
            const bytes = std.mem.asBytes(&val);
            @memcpy(out[pos..][0..4], bytes);
            pos += 4;
        } else {
            @memcpy(out[pos..][0..instr.raw.len], instr.raw);
            pos += instr.raw.len;
        }
    }

    return gpa.realloc(out, pos);
}

const SerInstr = struct {
    tag: InstrTag,
    raw: []const u8,
    i32_val: ?i32,
};

fn makePushInstr(val: i32) SerInstr {
    return .{ .tag = .Push, .raw = &.{}, .i32_val = val };
}

pub fn deserialize(data: []const u8, gpa: std.mem.Allocator) !std.ArrayList(vm.Instr) {
    var program = std.ArrayList(vm.Instr).initCapacity(gpa, data.len / 2) catch @panic("OOM");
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
            6 => {
                var buf: [8]u8 = undefined;
                @memcpy(buf[0..], data[i..][0..8]);
                const v = std.mem.readInt(usize, &buf, .little);
                i += 8;
                try program.append(gpa, .{ .PrintIdx = v });
            },
            7 => try program.append(gpa, .PrintAll),
            8 => try program.append(gpa, .Dup),
            9 => try program.append(gpa, .Pop),
            10 => {
                var buf: [8]u8 = undefined;
                @memcpy(buf[0..], data[i..][0..8]);
                const v = std.mem.readInt(usize, &buf, .little);
                i += 8;
                try program.append(gpa, .{ .PopIdx = v });
            },
            11 => {
                var buf: [4]u8 = undefined;
                @memcpy(buf[0..], data[i..][0..4]);
                const v = std.mem.readInt(i32, &buf, .little);
                i += 4;
                try program.append(gpa, .{ .Push = v });
            },
            12 => {
                var buf: [8]u8 = undefined;
                @memcpy(buf[0..], data[i..][0..8]);
                const v = std.mem.readInt(usize, &buf, .little);
                i += 8;
                try program.append(gpa, .{ .Jmp = v });
            },
            13 => {
                var buf: [8]u8 = undefined;
                @memcpy(buf[0..], data[i..][0..8]);
                const v = std.mem.readInt(usize, &buf, .little);
                i += 8;
                try program.append(gpa, .{ .JmpIfZ = v });
            },
            14 => try program.append(gpa, .EnabDefPop),
            else => return error.InvalidInstruction,
        }
    }
    return program;
}

// ---- Tests ----

const testing = std.testing;

fn buildPush(val: i32) [5]u8 {
    var buf: [5]u8 = undefined;
    buf[0] = @intFromEnum(InstrTag.Push);
    const bytes = std.mem.asBytes(&val);
    @memcpy(buf[1..5], bytes);
    return buf;
}

test "deserialize simple instructions" {
    const data = [_]u8{
        @intFromEnum(InstrTag.Add),
        @intFromEnum(InstrTag.Sub),
        @intFromEnum(InstrTag.Pop),
    };
    var prog = try deserialize(&data, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 3), prog.items.len);
    try testing.expect(prog.items[0] == .Add);
    try testing.expect(prog.items[1] == .Sub);
    try testing.expect(prog.items[2] == .Pop);
}

test "deserialize Push with i32 value" {
    const push_bytes = buildPush(42);
    var prog = try deserialize(&push_bytes, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), prog.items.len);
    try testing.expectEqual(@as(i32, 42), prog.items[0].Push);
}

test "deserialize Push with negative value" {
    const push_bytes = buildPush(-100);
    var prog = try deserialize(&push_bytes, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(i32, -100), prog.items[0].Push);
}

test "deserialize invalid tag returns error" {
    const data = [_]u8{255};
    try testing.expectError(error.InvalidInstruction, deserialize(&data, testing.allocator));
}

test "optimizer constant folds Push+Push+Add" {
    // Push 3, Push 4, Add → Push 7
    const p1 = buildPush(3);
    const p2 = buildPush(4);
    const code = p1 ++ p2 ++ [_]u8{@intFromEnum(InstrTag.Add)};
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);

    // Should be a single Push 7 (5 bytes)
    try testing.expectEqual(@as(usize, 5), result.len);
    var prog = try deserialize(result, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), prog.items.len);
    try testing.expectEqual(@as(i32, 7), prog.items[0].Push);
}

test "optimizer constant folds Push+Push+Mul" {
    const p1 = buildPush(5);
    const p2 = buildPush(6);
    const code = p1 ++ p2 ++ [_]u8{@intFromEnum(InstrTag.Mul)};
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);

    var prog = try deserialize(result, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(i32, 30), prog.items[0].Push);
}

test "optimizer constant folds Push+Push+Sub" {
    const p1 = buildPush(10);
    const p2 = buildPush(3);
    const code = p1 ++ p2 ++ [_]u8{@intFromEnum(InstrTag.Sub)};
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);

    var prog = try deserialize(result, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(i32, 7), prog.items[0].Push);
}

test "optimizer eliminates Push+Pop" {
    const p = buildPush(99);
    const code = p ++ [_]u8{@intFromEnum(InstrTag.Pop)};
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);
    try testing.expectEqual(@as(usize, 0), result.len);
}

test "optimizer eliminates Dup+Pop" {
    const code = [_]u8{
        @intFromEnum(InstrTag.Dup),
        @intFromEnum(InstrTag.Pop),
    };
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);
    try testing.expectEqual(@as(usize, 0), result.len);
}

test "optimizer chains multiple folds" {
    // Push 2, Push 3, Add, Push 4, Mul → Push 5, Push 4, Mul → Push 20
    const p1 = buildPush(2);
    const p2 = buildPush(3);
    const p3 = buildPush(4);
    const code = p1 ++ p2 ++ [_]u8{@intFromEnum(InstrTag.Add)} ++ p3 ++ [_]u8{@intFromEnum(InstrTag.Mul)};
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);

    var prog = try deserialize(result, testing.allocator);
    defer prog.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), prog.items.len);
    try testing.expectEqual(@as(i32, 20), prog.items[0].Push);
}

test "optimizer preserves non-optimizable code" {
    // Add alone cannot be folded
    const code = [_]u8{@intFromEnum(InstrTag.Add)};
    const result = try optimizeBytecode(&code, testing.allocator);
    defer testing.allocator.free(result);
    try testing.expectEqual(@as(usize, 1), result.len);
    try testing.expectEqual(@as(u8, @intFromEnum(InstrTag.Add)), result[0]);
}

test "cmd_map lookups" {
    const push_meta = cmd_map.get("Push").?;
    try testing.expectEqual(InstrTag.Push, push_meta.tag);
    try testing.expectEqual(Operand.int, push_meta.operand);

    const add_meta = cmd_map.get("Add").?;
    try testing.expectEqual(InstrTag.Add, add_meta.tag);
    try testing.expectEqual(Operand.none, add_meta.operand);

    const jmp_meta = cmd_map.get("Jmp").?;
    try testing.expectEqual(InstrTag.Jmp, jmp_meta.tag);
    try testing.expectEqual(Operand.idx, jmp_meta.operand);

    try testing.expect(cmd_map.get("NotACommand") == null);
}
