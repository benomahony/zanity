const billing = @import("billing.zig");
const shipping = @import("shipping.zig");
const tax = @import("tax.zig");

pub const handlers = .{ billing.handle, shipping.handle, tax.handle };
