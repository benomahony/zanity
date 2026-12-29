package sample

counter: int = 0 // want: public-static-field

total := 5 // want: public-static-field

@(private)
hidden: int

@(private = "file")
file_hidden := 1

LIMIT :: 10

Node :: struct {
	next: ^Node,
	kids: [dynamic]^Node, // want: pointer-collection
	named: map[string]^Node, // want: pointer-collection
	sizes: []int,
}

Padded :: struct { // want: padded-struct
	a: u8,
	b: u64,
	c: u8,
	d: u64,
	e: u8,
}

Packed :: struct #packed {
	a: u8,
	b: u64,
	c: u8,
	d: u64,
	e: u8,
}

Ordered :: struct {
	b: u64,
	d: u64,
	a: u8,
	c: u8,
	e: u8,
}
