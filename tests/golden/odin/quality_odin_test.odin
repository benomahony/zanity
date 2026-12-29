package sample

import "core:testing"

@(test)
test :: proc(t: ^testing.T) { // want: vague-test-name
	testing.expect_value(t, add(1, 2), 3)
}

@(test)
test_works :: proc(t: ^testing.T) { // want: vague-test-name
	testing.expect_value(t, add(1, 2), 3)
}

@(test)
adds_two_negative_numbers :: proc(t: ^testing.T) {
	testing.expect(t, add(-1, -2) == -3) // want: opaque-check
	testing.expect(t, is_sorted(xs))
	testing.expect(t, add(1, 2) == 3, "one and two make three")
}

@(test)
rejects_an_empty_name :: proc(t: ^testing.T) {
	_, err := parse("")
	testing.expect(t, err != nil) // want: broad-expected-error
	testing.expect_value(t, err, Parse_Error.Empty)
}

when false {
	@(test)
	parses_a_date :: proc(t: ^testing.T) { // want: skipped-test
		testing.expect_value(t, parse_date("x"), 1)
	}
}

when ODIN_OS == .Linux {
	@(test)
	reads_a_linux_clock :: proc(t: ^testing.T) {
		testing.expect_value(t, clock(), 1)
	}
}
