#[test]
fn reads_repo_fixture() {
    std::fs::read_to_string("fixtures/case.json");
    fs::read("testdata/case.json");
    std::fs::read_to_string("settings.toml");
    std::fs::write("fixtures/case.json", content);
}
