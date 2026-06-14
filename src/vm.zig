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

pub const VMError = error{
    StackUnderflow,
    StackOverflow,
    DivisionByZero,
    IndexOutOfBounds,
    IntegerOverflow,
    OutOfMemory,
};

pub const VM = struct {
    stack: std.ArrayList(i32),
    sp: usize = 0,
    def_pop: bool = true,
    gpa: std.mem.Allocator,

    pub fn init(gpa: std.mem.Allocator) VM {
        return .{
            .stack = std.ArrayList(i32).init(gpa),
            .gpa = gpa,
        };
    }

    pub fn enab_def_pop(self: *VM) void {
        self.def_pop = if (self.def_pop) false else true;
    }

    pub fn push(self: *VM, val: i32) VMError!void {
        if (self.sp >= self.stack.items.len) {
            self.stack.append(val) catch return error.OutOfMemory;
        } else {
            self.stack.items[self.sp] = val;
        }
        self.sp += 1;
    }

    pub fn pop(self: *VM) VMError!i32 {
        if (self.sp == 0) return error.StackUnderflow;
        self.sp -= 1;
        return self.stack.items[self.sp];
    }

    pub fn peek(self: *VM) VMError!i32 {
        if (self.sp == 0) return error.StackUnderflow;
        return self.stack.items[self.sp - 1];
    }

    pub fn run(self: *VM, program: []const Instr) VMError!void {
        var ip: usize = 0;
        while (ip < program.len) {
            const instr = program[ip];
            switch (instr) {
                .Push => |v| try self.push(v),
                .Add => {
                    const b: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const a: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const result = @as(i32, std.math.add(i32, a, b) catch return error.IntegerOverflow);
                    try self.push(result);
                },
                .Sub => {
                    const b: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const a: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const result = @as(i32, std.math.sub(i32, a, b) catch return error.IntegerOverflow);
                    try self.push(result);
                },
                .Mul => {
                    const b: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const a: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const result = @as(i32, std.math.mul(i32, a, b) catch return error.IntegerOverflow);
                    try self.push(result);
                },
                .Div => {
                    const b: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const a: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    if (b == 0) return error.DivisionByZero;
                    const result = std.math.divExact(i32, a, b) catch return error.IntegerOverflow;
                    try self.push(result);
                },
                .Pow => {
                    const b: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const a: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    const result = std.math.powi(i32, a, b) catch return error.IntegerOverflow;
                    try self.push(result);
                },
                .Print => {
                    const val: i32 = if (self.def_pop) try self.pop() else try self.peek();
                    std.debug.print("{}\n", .{val});
                },
                .PrintIdx => |v| {
                    if (v >= self.sp) return error.IndexOutOfBounds;
                    const val: i32 = self.stack.items[v];
                    std.debug.print("{}", .{val});
                },
                .PrintAll => {
                    const count = self.sp;
                    for (self.stack.items[0..count]) |val| {
                        std.debug.print("{}\n", .{val});
                    }
                    if (self.def_pop) self.sp = 0;
                },
                .Dup => {
                    const val: i32 = try self.peek();
                    try self.push(val);
                },
                .Pop => _ = try self.pop(),
                .PopIdx => |idx| {
                    if (idx >= self.sp) return error.IndexOutOfBounds;
                    _ = self.stack.orderedRemove(idx);
                    self.sp -= 1;
                },
                .Jmp => |target| {
                    ip = target - 1;
                },
                .JmpIfZ => |target| {
                    const val: i32 = try self.pop();
                    if (val == 0) ip = target - 1;
                },
                .EnabDefPop => self.enab_def_pop(),
            }
            ip += 1;
        }
    }
};
