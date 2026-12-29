package sample

nested :: proc(rows: [][]int) {
	for row in rows {
		if len(row) > 0 {
			for cell in row {
				if cell > 0 {
					for i in 0 ..< cell { // want: deep-nesting
						if i > 1 {
							use(i)
						}
					}
				}
			}
		}
	}
}

flat :: proc(rows: [][]int) {
	for row in rows {
		if len(row) == 0 {
			continue
		} else if len(row) == 1 {
			use(1)
		} else if len(row) == 2 {
			use(2)
		} else if len(row) == 3 {
			use(3)
		}
	}
}

scoped :: proc(enabled: bool, base: int) {
	limit := base * 2 // want: wide-scope
	if enabled {
		use(limit)
	}
}

shared :: proc(enabled: bool, base: int) {
	limit := base * 2
	if enabled {
		use(limit)
	}
	use(limit)
}

// FIXME: handle the empty list // want: suspicious-comment
later :: proc() {
	use(1)
}
