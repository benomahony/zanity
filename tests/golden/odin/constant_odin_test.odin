package sample

import "core:testing"

@(test)
rejects_constant_checks :: proc(t: ^testing.T) {
	testing.expect(t, true) // want: constant-test-assertion
	testing.expect(t, true, "always") // want: constant-test-assertion
	testing.expect_value(t, 1 + 1, 2) // want: constant-test-assertion
	testing.expect_value(t, "abc", "abc") // want: constant-test-assertion
	actual := calculate()
	testing.expect_value(t, actual, 2)
	testing.expect(t, actual > 1, "more than one")
	other.expect_value(t, 1, 1)
}

helper :: proc(t: ^testing.T) {
	testing.expect_value(t, 2, 2)
}
