//! Session validation and file operations.

const std = @import("std");

pub const MAX_SESSION_NAME_LEN = 64;

pub const SessionsDir = struct {
    dir: std.fs.Dir,
    path: []const u8,
};

pub fn validateSessionName(name: []const u8) !void {
    if (name.len == 0) return error.SessionNameEmpty;
    if (name.len > MAX_SESSION_NAME_LEN) return error.SessionNameTooLong;
    for (name) |c| {
        if (!std.ascii.isAlphanumeric(c) and c != '-' and c != '_') {
            return error.SessionNameInvalid;
        }
    }
}

pub fn sanitizeSessionName(buf: []u8, input: []const u8) ![]const u8 {
    std.debug.assert(buf.len >= input.len);
    std.debug.assert(input.len <= MAX_SESSION_NAME_LEN);

    for (input, 0..) |c, i| {
        if (std.ascii.isAlphanumeric(c) or c == '-' or c == '_') {
            buf[i] = c;
        } else {
            buf[i] = '-';
        }
    }

    const trimmed = std.mem.trim(u8, buf[0..input.len], "-");
    if (trimmed.len == 0) {
        return error.SessionNameEmpty;
    }

    if (trimmed.ptr != buf.ptr) {
        std.mem.copyForwards(u8, buf, trimmed);
    }

    return buf[0..trimmed.len];
}

pub fn getSessionsDir(allocator: std.mem.Allocator) !SessionsDir {
    const home = std.posix.getenv("HOME") orelse return error.NoHomeDirectory;
    const sessions_dir = try std.fs.path.join(allocator, &.{ home, ".local", "state", "prise", "sessions" });

    const dir = std.fs.openDirAbsolute(sessions_dir, .{ .iterate = true }) catch |err| {
        allocator.free(sessions_dir);
        if (err == error.FileNotFound) {
            return error.NoSessionsFound;
        }
        return err;
    };

    return .{ .dir = dir, .path = sessions_dir };
}

pub fn sessionExists(allocator: std.mem.Allocator, name: []const u8) bool {
    const result = getSessionsDir(allocator) catch return false;
    defer allocator.free(result.path);
    var dir = result.dir;
    defer dir.close();

    var filename_buf: [256]u8 = undefined;
    const filename = std.fmt.bufPrint(&filename_buf, "{s}.json", .{name}) catch return false;

    dir.access(filename, .{}) catch return false;
    return true;
}

test "validateSessionName" {
    try validateSessionName("valid-name_123");
    try validateSessionName("a");
    try validateSessionName("my-project");

    try std.testing.expectError(error.SessionNameEmpty, validateSessionName(""));
    try std.testing.expectError(error.SessionNameTooLong, validateSessionName("a" ** 65));
    try std.testing.expectError(error.SessionNameInvalid, validateSessionName("invalid name"));
    try std.testing.expectError(error.SessionNameInvalid, validateSessionName("invalid@name"));
    try std.testing.expectError(error.SessionNameInvalid, validateSessionName("invalid.name"));
}

test "sanitizeSessionName" {
    var buf: [MAX_SESSION_NAME_LEN]u8 = undefined;

    const result1 = try sanitizeSessionName(&buf, "my project");
    try std.testing.expectEqualStrings("my-project", result1);

    const result2 = try sanitizeSessionName(&buf, "---foo---");
    try std.testing.expectEqualStrings("foo", result2);

    const result3 = try sanitizeSessionName(&buf, "___test___");
    try std.testing.expectEqualStrings("___test___", result3);

    const result4 = try sanitizeSessionName(&buf, "  @my-cool_project#2024!!  ");
    try std.testing.expectEqualStrings("my-cool_project-2024", result4);

    try std.testing.expectError(error.SessionNameEmpty, sanitizeSessionName(&buf, "!!!"));
}
