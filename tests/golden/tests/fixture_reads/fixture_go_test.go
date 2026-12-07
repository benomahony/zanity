package sample
func TestReadsRepoFixture(t *testing.T) {
    os.ReadFile("fixtures/case.json")
    os.Open("testdata/case.json")
    os.ReadFile("settings.toml")
    os.WriteFile("fixtures/case.json", content, 0600)
}
