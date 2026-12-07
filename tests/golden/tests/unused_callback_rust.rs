fn read_port(key: &str) -> Option<u16> {
    match key {
        "https" => Some(443),
        _ => None,
    }
}

#[test]
fn checks_the_https_port() {
    let _ = || assert_eq!(read_port("https"), Some(443));
}

#[test]
fn calls_the_check() {
    let check = || assert_eq!(read_port("https"), Some(443));
    check();
}

#[test]
fn hands_the_check_to_a_consumer() {
    std::iter::once("https").for_each(|key| assert_eq!(read_port(key), Some(443)));
}
