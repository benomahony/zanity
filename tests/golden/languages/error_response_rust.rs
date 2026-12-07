fn request() -> impl ::axum::response::IntoResponse {
    match ::std::fs::read("version.txt") {
        Ok(data) => (::axum::http::StatusCode::OK, data),
        ::std::result::Result::Err(_) => (::axum::http::StatusCode::OK, b"could not read".to_vec()),
    }
}
