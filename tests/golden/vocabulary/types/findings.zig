const Finding = struct { line: u32 };
const Store = struct { rows: u32 };

pub fn sortFindings(found: []const Finding) usize {
    return found.len;
}

pub fn countFindings(store: Store) u32 {
    return store.rows;
}

pub fn dropFinding() void {}
