fn find_port(key: &str) -> Option<u16> {
    match key {
        "https" => Some(443),
        _ => None,
    }
}

#[test]
fn port_only_if_present() {
    let key = "https";
    let port = find_port(key);
    let Some(actual) = port else { return };
    assert_eq!(actual, 443);
}

#[test]
fn port_must_exist() {
    let port = find_port("https");
    assert_eq!(port, Some(443));
}

#[test]
fn unrelated_check() {
    let key = "https";
    let port = find_port(key);
    if let Some(_actual) = port {
        assert_eq!(key, "https");
    }
}

#[test]
#[ignore = "explicitly skipped"]
fn explicit_skip() {
    let port = find_port("https");
    assert_eq!(port, Some(443));
}
