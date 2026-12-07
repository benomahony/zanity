// Public mutable declarations expose a shared binding; instance fields and locals do not.
pub var retries: u32 = 3;
pub var counters: [2]u32 = .{ 0, 0 };
pub threadlocal var last_status: u32 = 0;

var hidden: u32 = 0;
pub const default_retries: u32 = 3;
pub const defaults: [2]u32 = .{ 0, 0 };

pub const Session = struct {
    retries: u32 = 0,
    pub var opened: usize = 0;
    var closed: usize = 0;
    pub const timeout: u32 = 30;
};

test "local binding" {
    var attempts: u32 = 0;
    attempts += 1;
}
