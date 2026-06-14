const std = @import("std");

pub const ParsedLine = struct {
    cmd: []const u8,
    val: ?[]const u8,
};

pub fn parseLine(line: []const u8) !?ParsedLine {
    const comment_idx: usize = std.mem.indexOf(u8, line, "#") orelse line.len;
    const clean_line: []const u8 = line[0..comment_idx];
    const trimmed: []const u8 = std.mem.trim(u8, clean_line, " \t");

    if (trimmed.len == 0) return null; // empty or comment line

    const parts = std.mem.splitScalar(u8, trimmed, ',');
    var it = parts;

    const cmd: []const u8 = it.next() orelse return error.InvalidSyntax;
    const val: ?[]const u8 = it.next();

    const cmd_trimmed: []const u8 = std.mem.trim(u8, cmd, " \t");
    const val_trimmed: ?[]const u8 = if (val) |v| std.mem.trim(u8, v, " \t") else null;

    return ParsedLine{
        .cmd = cmd_trimmed,
        .val = val_trimmed,
    };
}

// ---- Tests ----

const testing = std.testing;

test "simple command without value" {
    const result = (try parseLine("Add")).?;
    try testing.expectEqualStrings("Add", result.cmd);
    try testing.expect(result.val == null);
}

test "command with value" {
    const result = (try parseLine("Push, 42")).?;
    try testing.expectEqualStrings("Push", result.cmd);
    try testing.expectEqualStrings("42", result.val.?);
}

test "leading and trailing whitespace" {
    const result = (try parseLine("  Push ,  99  ")).?;
    try testing.expectEqualStrings("Push", result.cmd);
    try testing.expectEqualStrings("99", result.val.?);
}

test "tab whitespace" {
    const result = (try parseLine("\tPush\t,\t7\t")).?;
    try testing.expectEqualStrings("Push", result.cmd);
    try testing.expectEqualStrings("7", result.val.?);
}

test "comment-only line returns null" {
    try testing.expect(try parseLine("# this is a comment") == null);
}

test "empty line returns null" {
    try testing.expect(try parseLine("") == null);
    try testing.expect(try parseLine("   ") == null);
    try testing.expect(try parseLine("\t") == null);
}

test "inline comment is stripped" {
    const result = (try parseLine("Push, 5 # push five")).?;
    try testing.expectEqualStrings("Push", result.cmd);
    try testing.expectEqualStrings("5", result.val.?);
}

test "command only before comment" {
    const result = (try parseLine("Print # prints top")).?;
    try testing.expectEqualStrings("Print", result.cmd);
    try testing.expect(result.val == null);
}

test "negative value" {
    const result = (try parseLine("Push, -10")).?;
    try testing.expectEqualStrings("Push", result.cmd);
    try testing.expectEqualStrings("-10", result.val.?);
}
