package sample

import "core:testing"

@(test)
reaches_real_resources :: proc(t: ^testing.T) {
	time.sleep(time.Millisecond) // want: sleep-in-test
	for !ready() { // want: polling-loop
		time.sleep(time.Millisecond) // want: sleep-in-test
	}
	rand.int_max(6) // want: nondeterministic-test
	os.read_entire_file("config", context.allocator) // want: filesystem-in-test
	net.dial_tcp("example.com:80") // want: network-in-test
	os.process_start({command = {"ls"}}) // want: process-in-test
	libc.getchar() // want: stdin-in-test
	os.set_env("HOME", "/tmp") // want: shared-state-in-test
	os.create_temp_file("", "x") // want: unmanaged-temp-in-test
}

helper :: proc() {
	time.sleep(time.Millisecond)
	os.read_entire_file("config", context.allocator)
}
