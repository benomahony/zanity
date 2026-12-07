var backing: [3]u8 = .{ 1, 2, 3 };
const immutable: [3]u8 = .{ 4, 5, 6 };

// Binding is constant, but callers can write the elements through it.
pub const mutable_slice: []u8 = &backing;
pub const mutable_array: *[3]u8 = &backing;
pub const optional_view: ?[]u8 = &backing;
pub const inferred_array = &backing;
pub const inferred_view = backing[1..];
pub const explicit_cast = @as([]u8, &backing);

pub const Tables = struct {
    var entries: [2]u32 = .{ 1, 2 };
    pub const view = &entries;
    pub const readonly: []const u32 = &entries;
};

// The value, pointee, or visibility prevents writes through the public constant.
pub const fixed_value: [3]u8 = immutable;
pub const readonly_slice: []const u8 = &backing;
pub const readonly_array: *const [3]u8 = &backing;
pub const inferred_readonly = &immutable;
pub const inferred_readonly_view = immutable[1..];
const private_view: []u8 = &backing;
pub var reassignable_array: [3]u8 = .{ 0, 0, 0 }; // Covered by public-static-field.

pub const Inference = struct {
    pub const forward_view = &later;
    var later: [2]u8 = .{ 0, 1 };
};

pub const Unrelated = struct {
    const later: [2]u8 = .{ 0, 1 };
    pub const readonly_view = &later;
};

var mutable_items: [2]*const u8 = .{ &backing[0], &backing[1] };
pub const writable_slots: []*const u8 = &mutable_items;
pub const readonly_slots: []const *const u8 = &mutable_items;

var implicit_buffer = [_]u8{ 7, 8 };
pub const inferred_from_initializer = &implicit_buffer;
pub const optional_cast = @as(?[]u8, &implicit_buffer);
pub const cast_readonly = @as(?[]const u8, &implicit_buffer);
