async fn blocked() {
    ::std::thread::sleep(::std::time::Duration::from_secs(1));
}

async fn offloaded() {
    ::tokio::task::spawn_blocking(|| {
        ::std::thread::sleep(::std::time::Duration::from_secs(1));
    }).await.unwrap();
}

async fn zero() {
    ::std::thread::sleep(::std::time::Duration::ZERO);
}

fn synchronous() {
    ::std::thread::sleep(::std::time::Duration::from_secs(1));
}

async fn timer() {
    ::tokio::time::sleep(::std::time::Duration::from_secs(1)).await;
}

async fn lookalike() {
    fixture_thread::sleep(::std::time::Duration::from_secs(1));
}

mod fixture_thread {
    pub fn sleep(_duration: ::std::time::Duration) {}
}
