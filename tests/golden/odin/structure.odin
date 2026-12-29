package sample

countdown :: proc(n: int) -> int { // want: recursion
	return n == 0 ? 0 : countdown(n - 1)
}

// A method call is not a call of the procedure that makes it, even when the names match.
draw :: proc(shape: ^Shape) {
	log.info("drawing")
	shape->draw()
}

spin :: proc() {
	for { // want: unbounded-loop
		tick()
	}
}

spin_on_true :: proc() {
	for true { // want: unbounded-loop
		tick()
	}
}

bounded :: proc(xs: []int) {
	for x in xs {
		use(x)
	}
	for i in 0 ..< 10 {
		use(i)
	}
	for { // want: unbounded-loop
		if done() {
			break
		}
	}
}

place :: proc(a, b, c, d, e, f, g, h: int) { // want: long-parameter-list
	use(a, b, c, d, e, f, g, h)
}

// want-next: passthrough-wrapper
forward :: proc(x: int) -> int {
	return compute(x)
}

ignore :: proc(path: string) {
	data, err := load(path)
	if err != nil {} // want: swallowed-error
	use(data)
}

on_error :: proc(err: Error) {} // want: swallowed-error

handled :: proc(path: string) -> Error {
	data, err := load(path)
	if err != nil {
		return err
	}
	use(data)
	return nil
}
