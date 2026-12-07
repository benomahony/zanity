const std = struct {
    const Io = struct {
        const Dir = struct {
            fn cwd() Dir {
                return .{};
            }

            fn openFile(_: Dir, path: []const u8) error{Empty}!usize {
                if (path.len == 0) return error.Empty;
                return path.len;
            }

            fn openFileAbsolute(path: []const u8) error{Empty}!usize {
                return cwd().openFile(path);
            }
        };
    };
};

pub fn discardsLength(path: []const u8) !void {
    _ = try std.Io.Dir.cwd().openFile(path);
    _ = try std.Io.Dir.openFileAbsolute(path);
}
