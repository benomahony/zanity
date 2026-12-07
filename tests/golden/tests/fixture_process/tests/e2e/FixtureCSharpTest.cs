class FixtureCSharpTest {
    [Fact]
    void RunsFixtureProcess() {
        Process.Start("./fixtures/helper.exe");
        Process.Start("ls");
        Process.Start("/tmp/helper");
    }
}
