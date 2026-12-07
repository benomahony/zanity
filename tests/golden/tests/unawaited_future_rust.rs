use std::future::Future;
use std::task::{Context, Waker};

fn find_port(key: &str) -> Option<u16> {
    match key {
        "https" => Some(443),
        _ => None,
    }
}

#[test]
fn port_check_is_discarded() {
    let _ = async {
        assert_eq!(find_port("https"), Some(443));
    };
}

#[test]
fn port_check_is_polled() {
    let task = std::pin::pin!(async {
        assert_eq!(find_port("https"), Some(443));
    });
    let mut ctx = Context::from_waker(Waker::noop());
    assert!(task.poll(&mut ctx).is_ready());
}

#[test]
fn no_async_block_is_created() {
    assert_eq!(find_port("https"), Some(443));
}

#[test]
fn dropping_an_unused_empty_marker_is_harmless() {
    let _ = async {};
    drop(async { panic!("dropping a future must not poll it"); });
}
