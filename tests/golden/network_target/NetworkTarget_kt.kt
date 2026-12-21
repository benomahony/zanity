import java.net.URL

fun fetch(url: String) {
    URL(url).readText()
}

fun connect(url: String) {
    Jsoup.connect(url)
}

fun fetchHealth(url: String) {
    URL("https://health.example.invalid").readText()
}

fun fetchLocal(url: String) {
    val fixed = "https://health.example.invalid"
    URL(fixed).readText()
}
