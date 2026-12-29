package sample

reads :: proc(path: string) {
	os.read_entire_file(path, context.allocator) // want: parameter-file-path
	os.read_entire_file("config.json", context.allocator)
}

formats :: proc(template: string, name: string) {
	fmt.printf(template, name) // want: parameter-format-string, parameter-log-message
	fmt.sbprintf(&builder, template, name) // want: parameter-format-string
	fmt.printf("%s", name)
}

logs :: proc(message: string) {
	log.info(message) // want: parameter-log-message
	log.infof("received %q", message)
}

dials :: proc(address: string) {
	net.dial_tcp(address) // want: parameter-network-target
	net.dial_tcp("example.com:443")
}

responds :: proc(ctx: ^server.Ctx, html: string, language: string) {
	server.respond_html(ctx, html) // want: parameter-raw-html
	server.set_header(ctx, "Content-Language", language) // want: parameter-header-value
	server.respond_html(ctx, "<p>ok</p>")
}

reserves :: proc(count: int) {
	xs := make([]int, count) // want: parameter-allocation-size
	ys := make([]int, 16)
	use(xs, ys)
}

parses :: proc(text: string) {
	n, _ := strconv.parse_int(text) // want: missing-integer-radix
	m, _ := strconv.parse_int(text, 10)
	use(n, m)
}

times :: proc(start: i64) {
	elapsed := time.to_unix_nanoseconds(time.now()) - start // want: wall-clock-duration
	gap := time.diff(began, time.now()) // want: wall-clock-duration
	steady := time.tick_since(tick)
	use(elapsed, gap, steady)
}
