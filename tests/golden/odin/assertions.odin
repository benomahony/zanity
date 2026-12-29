package sample

unexplained :: proc(n: int) -> int { // want: assertion-density
	assert(n > 0) // want: assertion-message
	return n
}

explained :: proc(n: int) -> int {
	assert(n > 0, "n counts items, so it is positive")
	fmt.assertf(n < 10, "expected n < 10, got %v", n)
	return n
}

pops :: proc(xs: ^[dynamic]int) { // want: assertion-density
	assert(pop(xs) == 1, "the last is one") // want: assertion-side-effect
	assert(len(xs) >= 0, "never negative") // want: guaranteed-length
	size := cap(xs)
	assert(size >= 0, "never negative") // want: guaranteed-length
	limit := 5
	assert(limit == 5, "just set") // want: constant-assertion
}

guarded :: proc(n: int) -> int { // want: assertion-density
	if n == 0 {
		return 0
	}
	assert(n != 0, "n is not zero") // want: guarded-assertion
	return n
}

unwrapped :: proc(limit: Maybe(int)) -> int { // want: assertion-density
	assert(limit != nil, "a limit is set") // want: redundant-null-check
	return limit.?
}

checked_then_logged :: proc(limit: Maybe(int)) -> int { // want: assertion-density
	assert(limit != nil, "a limit is set")
	log.info("limited")
	return limit.?
}

unproven :: proc(n: int) -> int {
	if !ready() {
		return 0
	}
	assert(ready(), "still ready")
	assert(n > 0, "n counts items")
	return n
}
