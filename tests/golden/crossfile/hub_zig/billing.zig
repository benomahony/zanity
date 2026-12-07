const registry = @import("registry.zig");

pub fn handle() usize { return registry.handlers.len; }
