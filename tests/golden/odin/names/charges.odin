package sample

charge :: proc(amount: int) -> int { // want: duplicate-name
	return amount * 3
}

Invoice_Line :: struct { // want: name-drift
	total: int,
}
