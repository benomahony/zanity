package sample

area :: proc(width, height, depth: int) -> int { // want: dead-parameter
	base := width * height
	return base
}

// The caller's procedure type fixes this signature, so the unused parameter has to stay.
on_key :: proc(window: Window, key: int) {
	log.info(key)
}

on_mouse :: proc(window: Window, button: int) {
	log.info(button)
}

setup :: proc(window: Window) {
	set_key_callback(window, on_key)
	table := Callbacks{mouse = on_mouse}
	install(table)
}

discarded :: proc(_: int, y: int) -> int {
	return y
}

foreign lib {
	puts :: proc(text: cstring) -> int ---
}

join_all :: proc(parts: ..string) -> int { // want: variadic-parameter
	return len(parts)
}
