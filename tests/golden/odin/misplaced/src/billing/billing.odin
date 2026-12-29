package billing

invoice_total :: proc(amount: int) -> int {
	return amount
}

@(test)
test_invoice_total :: proc(t: ^testing.T) {}

@(test)
test_parcel_label :: proc(t: ^testing.T) {} // want: misplaced-test
