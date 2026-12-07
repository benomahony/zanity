class FixtureJavaTest {
    @Test
    void readsRepoFixture() {
        Files.readString(Path.of("fixtures/case.json"));
        Files.readAllBytes(Path.of("testdata/case.json"));
        Files.readString(Path.of("settings.toml"));
        Files.writeString(Path.of("fixtures/case.json"), content);
        Files.readString(Path.of("fixtures/case.json", extra));
    }
}
