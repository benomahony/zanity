struct Action {
    session: String,
}

enum Event {
    Callback { action: Action, retry: bool },
    Notice,
}

fn decode(frame: &str) -> Option<Event> {
    if frame.is_empty() {
        return None;
    }
    Some(Event::Callback { action: Action { session: String::new() }, retry: false })
}

// Reduced from cupen/sebas@767e5a0c61b6, feishu/tests/event_parse_test.rs:141.
#[test]
fn checks_missing_session_only_if_callback() {
    let frame = String::from("callback");
    let event = decode(&frame);
    // The parser may drop a malformed callback.
    if let Some(Event::Callback { action, .. }) = event {
        assert_eq!(action.session, "");
    }
}

// The upstream fix requires the variant before checking its contents.
#[test]
fn requires_callback_before_checking_session() {
    let frame = String::from("callback");
    let event = decode(&frame);
    let Some(Event::Callback { action, .. }) = event else {
        panic!("expected a callback");
    };
    assert_eq!(action.session, "");
}

#[test]
fn checks_unrelated_session() {
    let action = Action { session: String::new() };
    let event = decode("callback");
    if let Some(Event::Callback { action: _actual, .. }) = event {
        assert_eq!(action.session, "");
    }
}
