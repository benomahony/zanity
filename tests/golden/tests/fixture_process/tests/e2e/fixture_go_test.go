package sample
func TestRunsFixtureProcess(t *testing.T) {
    exec.Command("./fixtures/helper")
    exec.CommandContext(ctx, "./testdata/helper")
    exec.Command("ls")
    exec.CommandContext(ctx, "/tmp/helper")
}
