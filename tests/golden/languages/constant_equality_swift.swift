func changingArray(_ next: () -> Int) {
    let values = [next()]
    assert(values == [next()])
}
func fixedValue() {
    let value = 7
    assert(value == 7)
}
