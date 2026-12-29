package sample

collect :: proc(names: []string) {
	for name in names {
		label := strings.concatenate({"user ", name}) // want: allocation-in-loop, dynamic-allocation
		use(label)
	}
}

gather :: proc(names: []string) {
	found: [dynamic]string
	for name in names {
		append(&found, name) // want: dynamic-allocation
	}
}

init_table :: proc() {
	table = make([]int, 64)
}

Address :: struct {
	city: string,
}

Order :: struct {
	customer: ^Customer,
	inline: Address,
}

totals :: proc(orders: []Order) {
	for order in orders {
		use(order.customer.name) // want: field-chain-in-loop
		use(order.inline.city)
	}
}

measures :: proc(rows: []Row, title: string) {
	for row in rows {
		use(row, strings.trim_space(title)) // want: invariant-in-loop
	}
}

reaches :: proc(order: ^Order) {
	use(order.customer.address.country.region.name) // want: message-chain
}

prices :: proc(order: ^Order, rate: f64) -> f64 {
	if order.total * rate + order.shipping > 100 { // want: duplicated-expression
		return order.total * rate + order.shipping
	}
	log.info(order.total * rate + order.shipping)
	return 0
}
