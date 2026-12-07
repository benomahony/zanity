const Customer = struct { score: u32 };
const Order = struct { customer: *const Customer };
const InlineOrder = struct { customer: Customer };

pub fn scores(orders: []const Order, fallback: Order) u64 {
    var total: u64 = 0;
    for (orders) |item| {
        total += item.customer.score;
        total += fallback.customer.score;
    }
    return total;
}

pub fn inlineScores(orders: []const InlineOrder) u64 {
    var total: u64 = 0;
    for (orders) |item| {
        total += item.customer.score;
    }
    return total;
}

pub fn localRows(orders: [2]Order) u64 {
    const rows: [2]Order = orders;
    var total: u64 = 0;
    for (rows, 0..) |item, i| {
        total += item.customer.score + i;
    }
    return total;
}

pub fn scoreOnce(order: Order) u32 {
    return order.customer.score;
}
