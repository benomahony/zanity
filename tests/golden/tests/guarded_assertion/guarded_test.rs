
#[test]
fn checks_ready_only_when_true() {
    let result = ready();
    if result {
        assert_eq!(result, true);
    }
}

#[test]
fn checks_ready_unconditionally() {
    let result = ready();
    assert_eq!(result, true);
}

#[test]
fn checks_both_paths() {
    let result = ready();
    if result {
        assert_eq!(result, true);
    } else {
        assert_eq!(result, false);
    }
}

#[test]
fn checks_after_branch() {
    let result = ready();
    if result {
        assert_eq!(result, true);
    }
    assert_eq!(result, true);
}

#[test]
fn checks_different_guard() {
    let result = ready();
    if enabled {
        assert_eq!(result, true);
    }
}

#[test]
fn checks_different_value() {
    let result = ready();
    if result {
        assert_eq!(other, true);
    }
}
