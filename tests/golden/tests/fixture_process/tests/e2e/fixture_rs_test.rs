#[test]
fn runs_fixture_process() {
    std::process::Command::new("./fixtures/helper");
    std::process::Command::new("ls");
    std::process::Command::new("/tmp/helper");
}
