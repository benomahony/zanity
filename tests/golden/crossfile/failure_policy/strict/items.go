package items

func empty(failure error) ([]int, error) {
    if failure != nil { return []int{}, nil } // expect empty
    return []int{1}, nil
}

func fabricated(failure error) ([]int, error) {
    if failure != nil { return []int{2}, nil } // expect fabricated
    return []int{1}, nil
}

func mixed(failure error, cached int) ([]int, error) {
    if failure != nil { return []int{cached, 2}, nil }
    return []int{1}, nil
}

func propagates(failure error) ([]int, error) {
    if failure != nil { return []int{}, failure }
    return []int{1}, nil
}
