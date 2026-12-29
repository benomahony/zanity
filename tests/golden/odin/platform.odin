// rules: dead-parameter, passthrough-wrapper, invariant-in-loop
#+build js, freestanding
package sample

_rename :: proc(from: string, to: string) -> Error {
	err: Error = .Unsupported
	return err
}

_sync :: proc() {
	unimplemented()
}

count_in_range :: proc(items: []int, colors: []int) -> int {
	found := 0
	for item in items {
		if item >= len(colors) {
			found += 1
		}
	}
	return found
}
