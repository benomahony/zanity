package sample

report :: proc(orders: []Order, rate: f64) -> f64 {
	paid := 0 // want: extractable-block
	total := 0.0
	for order in orders {
		if order.paid {
			paid += 1
			total += order.amount * rate
		}
	}
	fmt.println("Report")
	fmt.println("paid", paid)
	fmt.println("orders", len(orders))
	fmt.println("total", total)
	fmt.println("line 0")
	fmt.println("line 1")
	fmt.println("line 2")
	fmt.println("line 3")
	fmt.println("line 4")
	fmt.println("line 5")
	fmt.println("line 6")
	fmt.println("line 7")
	fmt.println("line 8")
	fmt.println("line 9")
	fmt.println("line 10")
	fmt.println("line 11")
	fmt.println("line 12")
	fmt.println("line 13")
	fmt.println("line 14")
	fmt.println("line 15")
	fmt.println("line 16")
	fmt.println("line 17")
	fmt.println("line 18")
	fmt.println("line 19")
	fmt.println("line 20")
	fmt.println("line 21")
	fmt.println("line 22")
	fmt.println("line 23")
	fmt.println("line 24")
	fmt.println("line 25")
	fmt.println("line 26")
	fmt.println("line 27")
	fmt.println("line 28")
	fmt.println("line 29")
	fmt.println("line 30")
	fmt.println("line 31")
	fmt.println("line 32")
	fmt.println("line 33")
	fmt.println("line 34")
	fmt.println("line 35")
	fmt.println("line 36")
	fmt.println("line 37")
	fmt.println("line 38")
	fmt.println("line 39")
	fmt.println("line 40")
	fmt.println("line 41")
	fmt.println("line 42")
	fmt.println("line 43")
	fmt.println("line 44")
	return total
}
