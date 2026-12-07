class FixtureCSharpTest {
    [Fact]
    void ReadsRepoFixture() {
        File.ReadAllText("fixtures/case.json");
        File.ReadAllBytes("testdata/case.json");
        File.ReadAllText("settings.toml");
        File.WriteAllText("fixtures/case.json", content);
    }
}
