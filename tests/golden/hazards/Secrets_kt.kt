package demo

class Credentials {
    val apiKey = "demodemodemodemo"
    var password: String = "hunter2hunter2"
    private val accessKey = System.getenv("ACCESS_KEY")
    val passwordEnv = "DB_PASSWORD"
    val dbSecret = "changeme"
    val title = "hello world"

    fun connect(authToken: String, name: String) {
        log.info("auth $authToken")
        println(password)
        logger.warn("login by ${apiKey}")
        log.info("done for $name")
        println(name)
        var clientSecret = ""
        clientSecret = "c1ientS3cretValue"
        val regionName = "eu-west-1"
    }
}
