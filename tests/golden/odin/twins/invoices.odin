package sample

invoice_total :: proc(items: []u32, rate: u32) -> u32 { // want: structural-twins
	total: u32 = 0
	for item in items {
		if item > 10 {
			total += item * rate
		} else {
			total += item
		}
	}
	return total
}
