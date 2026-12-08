const assert = @import("std").debug.assert;

fn checked(value: usize) usize {
    assert(value > 0);
    return value;
}

pub fn main() void {
    if (checked(1) != 1) @panic("checked() did not return its input");
}
