package sample

charge :: proc(amount: int, rate: int) -> int { // want: duplicate-name
	log.info(amount)
	return amount - rate
}

Line_Invoice :: struct {
	total: int,
}
