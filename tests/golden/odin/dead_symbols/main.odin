package main

import "core:fmt"

main :: proc() {
	fmt.println(total({1, 2, 3}))
}

total :: proc(items: []int) -> int {
	sum := 0
	for item in items {
		sum += scaled(item)
	}
	return sum
}

@(private)
scaled :: proc(value: int) -> int {
	return value * 2
}

@(private)
never_used :: proc(value: int) -> int { // want: dead-symbol
	return value + 1
}

@(private = "file")
Orphan :: struct { // want: dead-symbol
	name: string,
}

// Any importer can call a procedure without @(private).
public_but_unused :: proc() -> int {
	return 1
}

@(init)
register :: proc "contextless" () {
	registered = true
}

@(test)
adds_up :: proc(t: ^testing.T) {
	testing.expect_value(t, total({1}), 2)
}

// The C library defines these, and importers call them.
foreign lib {
	c_total :: proc(items: [^]i32, count: i32) -> i32 ---
	@(link_name = "c_reset")
	reset :: proc() ---
	@(private)
	c_unused :: proc() --- // want: dead-symbol
}

when ODIN_OS == .Windows {
	open_console :: proc() -> int {
		return 3
	}

	foreign console {
		attach :: proc() ---
	}
}

@(require_results, private)
rounded :: proc(value: f64) -> f64 { // want: dead-symbol
	return value * 10
}

@(private, require_results)
truncated :: proc(value: f64) -> f64 { // want: dead-symbol
	return value * 100
}

@(private, fini)
close_everything :: proc "contextless" () {
	registered = false
}

@(link_name = "Bundle_privatePath")
bundle_path :: proc() -> int {
	return 4
}
