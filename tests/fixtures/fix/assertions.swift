func validate(_ count: Int) {
    assert(count > 0)
}

func requireInput(_ count: Int) {
    precondition(count > 0)
}

validate(0)
requireInput(1)
