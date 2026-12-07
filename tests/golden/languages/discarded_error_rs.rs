fn ignore() {
    let _ = std::fs::read("file");
}
fn propagate() -> std::io::Result<()> {
    let _ = std::fs::read("file")?;
    Ok(())
}
fn use_result() {
    let result = std::fs::read("file");
    assert!(result.is_ok());
}
fn ordinary() {
    let _ = (1, 2);
}
