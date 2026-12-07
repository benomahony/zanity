fn load() ![]const u8 {
    return error.Missing;
}

fn empty() []const u8 {
    return load() catch {
        return &.{}; // expect empty
    };
}

fn fabricated() []const u8 {
    return load() catch {
        return &[_]u8{2}; // expect fabricated
    };
}

fn usesError() ![]const u8 {
    return load() catch {
        return error.Missing;
    };
}
