fn load() !bool {
    return error.Missing;
}

fn ignores() void {
    _ = load() catch false;
}

fn propagates() !void {
    _ = try load();
}

fn usesValue() bool {
    return load() catch false;
}
