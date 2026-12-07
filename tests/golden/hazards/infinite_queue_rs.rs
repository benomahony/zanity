fn unbounded() {
    let _ = ::std::sync::mpsc::channel::<u8>();
}

fn bounded() {
    let _ = ::std::sync::mpsc::sync_channel::<u8>(16);
}

fn different_api() {
    let _ = fixture::channel::<u8>();
}

mod fixture {
    pub fn channel<T>() -> Vec<T> { Vec::with_capacity(16) }
}
