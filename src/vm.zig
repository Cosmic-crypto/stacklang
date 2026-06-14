const std = @import("std");

pub const Instr = union(enum) {
    Add: void,
    Sub: void,
    Mul: void,
    Div: void,
    Pow: void,
    Print: void,
    PrintIdx: usize,
    PrintAll: void,
    Dup: void,
    Pop: void,
    PopIdx: usize,
    Push: i32,
    Jmp: usize,
    JmpIfZ: usize,
    EnabDefPop: void,
};

pub const VM = struct {
    stack: std.ArrayList(i32),
    sp: usize = 0,
    def_pop: bool = true,
    gpa: std.mem.Allocator,

    pub fn init(gpa: std.mem.Allocator) VM {
        return .{
            .stack = std.ArrayList(i32).initCapacity(gpa, 0) catch @panic("OOM"),
            .gpa = gpa,
        };
    }

    pub fn deinit(self: *VM) void {
        self.stack.deinit(self.gpa);
    }

    pub fn enab_def_pop(self: *VM) void {
        self.def_pop = if (self.def_pop) false else true;
    }

    pub fn push(self: *VM, val: i32) void {
        if (self.sp >= self.stack.items.len) {
            self.stack.append(self.gpa, val) catch @panic("Stack overflow");
        } else {
            self.stack.items[self.sp] = val;
        }
        self.sp += 1;
    }

    pub fn pop(self: *VM) i32 {
        if (self.sp == 0) @panic("Stack underflow");
        self.sp -= 1;
        return self.stack.items[self.sp];
    }

    pub fn peek(self: *VM) i32 {
        if (self.sp == 0) @panic("Stack underflow");
        return self.stack.items[self.sp - 1];
    }

    pub fn run(self: *VM, program: []const Instr) void {
        var ip: usize = 0;
        while (ip < program.len) {
            const instr = program[ip];
            switch (instr) {
                .Push => |v| self.push(v),
                .Add => {
                    const b: i32 = if (self.def_pop) self.pop() else self.peek();
                    const a: i32 = if (self.def_pop) self.pop() else self.peek();
                    self.push(a + b);
                },
                .Sub => {
                    const b: i32 = if (self.def_pop) self.pop() else self.peek();
                    const a: i32 = if (self.def_pop) self.pop() else self.peek();
                    self.push(a - b);
                },
                .Mul => {
                    const b: i32 = if (self.def_pop) self.pop() else self.peek();
                    const a: i32 = if (self.def_pop) self.pop() else self.peek();
                    self.push(a * b);
                },
                .Div => {
                    const b: i32 = if (self.def_pop) self.pop() else self.peek();
                    const a: i32 = if (self.def_pop) self.pop() else self.peek();
                    self.push(@divExact(a, b));
                },
                .Pow => {
                    const b: i32 = if (self.def_pop) self.pop() else self.peek();
                    const a: i32 = if (self.def_pop) self.pop() else self.peek();
                    self.push(std.math.pow(i32, a, b));
                },
                .Print => {
                    const val: i32 = if (self.def_pop) self.pop() else self.peek();
                    std.debug.print("{}\n", .{val});
                },
                .PrintIdx => |v| {
                    const val: i32 = self.stack.items[v];
                    std.debug.print("{}", .{val});
                },
                .PrintAll => {
                    for (self.stack.items) |val| {
                        std.debug.print("{}\n", .{val});
                        if (self.def_pop) _ = self.pop();
                    }
                },
                .Dup => {
                    const val: i32 = self.peek();
                    self.push(val);
                },
                .Pop => _ = self.pop(),
                .PopIdx => |idx| _ = self.stack.orderedRemove(idx),
                .Jmp => |target| ip = target - 1,
                .JmpIfZ => |target| {
                    const val: i32 = self.pop();
                    if (val == 0) ip = target - 1;
                },
                .EnabDefPop => self.enab_def_pop(),
            }
            ip += 1;
        }
    }
};

// ---- Tests ----

const testing = std.testing;

fn testVM() VM {
    return VM.init(testing.allocator);
}

test "push and pop" {
    var v = testVM();
    defer v.deinit();
    v.push(42);
    try testing.expectEqual(@as(i32, 42), v.pop());
}

test "push multiple and pop order" {
    var v = testVM();
    defer v.deinit();
    v.push(1);
    v.push(2);
    v.push(3);
    try testing.expectEqual(@as(i32, 3), v.pop());
    try testing.expectEqual(@as(i32, 2), v.pop());
    try testing.expectEqual(@as(i32, 1), v.pop());
}

test "peek does not remove" {
    var v = testVM();
    defer v.deinit();
    v.push(10);
    try testing.expectEqual(@as(i32, 10), v.peek());
    try testing.expectEqual(@as(i32, 10), v.peek());
    try testing.expectEqual(@as(usize, 1), v.sp);
}

test "enab_def_pop toggles" {
    var v = testVM();
    defer v.deinit();
    try testing.expect(v.def_pop);
    v.enab_def_pop();
    try testing.expect(!v.def_pop);
    v.enab_def_pop();
    try testing.expect(v.def_pop);
}

test "run Add instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 3 }, .{ .Push = 4 }, .Add };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 7), v.pop());
}

test "run Sub instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 10 }, .{ .Push = 3 }, .Sub };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 7), v.pop());
}

test "run Mul instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 5 }, .{ .Push = 6 }, .Mul };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 30), v.pop());
}

test "run Div instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 20 }, .{ .Push = 4 }, .Div };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 5), v.pop());
}

test "run Pow instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 2 }, .{ .Push = 10 }, .Pow };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 1024), v.pop());
}

test "run Dup instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 7 }, .Dup };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 7), v.pop());
    try testing.expectEqual(@as(i32, 7), v.pop());
}

test "run Pop instruction" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{ .{ .Push = 1 }, .{ .Push = 2 }, .Pop };
    v.run(&prog);
    try testing.expectEqual(@as(usize, 1), v.sp);
    try testing.expectEqual(@as(i32, 1), v.pop());
}

test "run JmpIfZ jumps when zero" {
    var v = testVM();
    defer v.deinit();
    // Push 0, JmpIfZ to instr 4 (skip Push 99), Push 42
    const prog = [_]Instr{
        .{ .Push = 0 },
        .{ .JmpIfZ = 3 }, // jump to index 3 (ip becomes 3-1=2, then +1=3)
        .{ .Push = 99 },
        .{ .Push = 42 },
    };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 42), v.pop());
    try testing.expectEqual(@as(usize, 0), v.sp);
}

test "run JmpIfZ does not jump when nonzero" {
    var v = testVM();
    defer v.deinit();
    const prog = [_]Instr{
        .{ .Push = 1 },
        .{ .JmpIfZ = 4 },
        .{ .Push = 99 },
    };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 99), v.pop());
}

test "run EnabDefPop with arithmetic" {
    var v = testVM();
    defer v.deinit();
    // With def_pop off, Add peeks sp-1 for both a and b (same value)
    const prog = [_]Instr{
        .{ .Push = 5 },
        .{ .Push = 3 },
        .EnabDefPop, // turn off def_pop
        .Add,        // peeks top (3) twice → pushes 3+3=6
    };
    v.run(&prog);
    // Stack should be: 5, 3, 6
    try testing.expectEqual(@as(i32, 6), v.pop());
    try testing.expectEqual(@as(i32, 3), v.pop());
    try testing.expectEqual(@as(i32, 5), v.pop());
}

test "run chained arithmetic" {
    var v = testVM();
    defer v.deinit();
    // (2 + 3) * 4 = 20
    const prog = [_]Instr{
        .{ .Push = 2 },
        .{ .Push = 3 },
        .Add,
        .{ .Push = 4 },
        .Mul,
    };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 20), v.pop());
}

test "run Jmp instruction" {
    var v = testVM();
    defer v.deinit();
    // Jmp over Push 99
    const prog = [_]Instr{
        .{ .Jmp = 2 }, // ip = 2-1=1, then +1=2 → skip index 1
        .{ .Push = 99 },
        .{ .Push = 42 },
    };
    v.run(&prog);
    try testing.expectEqual(@as(i32, 42), v.pop());
    try testing.expectEqual(@as(usize, 0), v.sp);
}
