class FixtureJavaTest {
    @Test
    void runsFixtureProcess() {
        Runtime.getRuntime().exec("./fixtures/helper");
        Runtime.getRuntime().exec("ls");
        Runtime.getRuntime().exec("./fixtures/helper && ls");
    }
}
