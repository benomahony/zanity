class IsolationTest {
    @Test
    fun reachesOut() {
        System.setProperty("mode", "test")
        Files.readString(Path.of("config.json"))
        Files.writeString(tempDir.resolve("out.txt"), "ok")
        Files.createTempFile("x", ".txt")
        HttpClient.newHttpClient()
        DriverManager.getConnection("jdbc:postgresql://db/app")
        DriverManager.getConnection("jdbc:h2:mem:test")
        Runtime.getRuntime().exec("ls")
    }

    @Test
    fun namesResourcesWithoutOpeningThem() {
        val page = URL("https://example.com")
        val address = URI.create("https://example.com")
        val request = Request.Builder().url("https://example.com").build()
        val report = File("report.txt")
    }

    @Test
    fun opensWhatItNames() {
        URL("https://example.com").readText()
        File("report.txt").readLines()
    }

    @Test
    fun callsAnInProcessClient() {
        client.get("/health")
    }

    fun helper() {
        System.setProperty("mode", "prod")
        Runtime.getRuntime().exec("ls")
    }
}
