fn session_token() -> u64 {
    fastrand::u64(..)
}

fn secure_session_token() -> u64 {
    OsRng.next_u64()
}
