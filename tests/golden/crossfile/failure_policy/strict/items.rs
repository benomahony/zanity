fn empty() -> [usize; 0] {
    match std::fs::read("example") {
        Ok(_) => [],
        Err(_) => [], // expect empty
    }
}
fn fabricated() -> [usize; 1] {
    match std::fs::read("example") {
        Ok(item) => [item.len()],
        Err(_) => [2], // expect fabricated
    }
}
fn mixed(cached: usize) -> [usize; 2] {
    match std::fs::read("example") {
        Ok(item) => [item.len(), 0],
        Err(_) => [cached, 2],
    }
}
