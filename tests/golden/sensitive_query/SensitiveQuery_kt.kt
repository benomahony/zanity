import java.net.URL

fun fetch() {
    URL("https://example.invalid/login?password=visible")
    Request.Builder().url("https://example.invalid/data?api_key=abc&q=x").build()
    URL("https://example.invalid/search?q=public")
    println("https://example.invalid/login?password=visible")
}
