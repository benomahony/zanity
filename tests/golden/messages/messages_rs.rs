fn check(size: i64, path: Option<&str>) {
    if size < 0 {
        panic!("invalid argument");
    }
    let p = path.expect("E_NO_PATH");
    if size > 10 {
        panic!("size {} is over 10; lower --size", size);
    }
}

fn reserve(count: usize, capacity: usize) -> usize {
    assert!(count <= capacity, "reserving {} of {} slots; release some first", count, capacity);
    assert!(count > 0, "count > 0");
    capacity - count
}
