package sample

// A complaint. // want-next: term-doc-mismatch
Finding :: struct {
	rule: string,
}

// The database kept between runs.
Store :: struct {
	path: string,
}

client_total :: proc(amount: int) -> int { // want: non-canonical-term
	return amount * 2
}

Queue_Manager :: struct { // want: forbidden-term
	size: int,
}

sort_finding :: proc(finding: Finding) {
	use(finding)
}

drop_finding :: proc(count: int) { // want: term-without-type
	use(count)
}
