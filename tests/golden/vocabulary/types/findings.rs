pub struct Finding {
    pub line: u32,
}

pub struct Store {
    pub rows: u32,
}

pub fn sort_findings(found: &[Finding]) -> usize {
    found.len()
}

pub fn count_findings(store: &Store) -> u32 {
    store.rows
}

pub fn drop_finding() {}
