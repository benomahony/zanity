package sample

conditions :: proc(x: f64, n: int) {
	if n > 1 {} // want: empty-block
	if n > 2 {
		use(n)
	} else {} // want: empty-block
	for n > 3 {} // want: empty-block
	if true { // want: constant-condition
		use(n)
	}
	for false { // want: constant-condition
		use(n)
	}
	if x == 0.1 { // want: float-equality
		use(n)
	}
	if x == 0.0 {
		use(n)
	}
	use(n / 0) // want: divide-by-zero
	use(n %% 0) // want: divide-by-zero
	use(n / 2)
}

switches :: proc(n: int, c: Color) {
	switch n { // want: missing-default
	case 1:
		use(n)
	case 2:
		use(n)
	}
	switch n {
	case 1:
		use(n)
	case:
		use(0)
	}
	// The compiler requires a switch over an enum to cover every value.
	switch c {
	case .Red:
		use(1)
	case .Green:
		use(2)
	}
}

locks :: proc(m: ^sync.Mutex) {
	sync.mutex_lock(m) // want: empty-synchronized
	sync.mutex_unlock(m)
	sync.mutex_lock(m) // want: empty-synchronized
	// The lock protects nothing.
	sync.mutex_unlock(m)
	sync.mutex_lock(m)
	use(1)
	sync.mutex_unlock(m)
}

unchecked :: proc(xs: []int, i: int) -> int #no_bounds_check { // want: relaxed-check
	return xs[i]
}

debugging :: proc() {
	intrinsics.debug_trap() // want: debug-leftover
}

leave :: proc() {
	os.exit(1) // want: process-exit
}

main :: proc() {
	os.exit(0)
}

old :: proc(text: string) -> int {
	return strconv.atoi(text) // want: obsolete-call
}

script :: proc(L: ^lua.State, source: cstring) {
	lua.L_dostring(L, source) // want: forbidden-call
}
