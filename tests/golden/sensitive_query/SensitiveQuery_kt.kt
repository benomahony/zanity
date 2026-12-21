import java.net.URL

fun fetch(client: HttpClient) {
    URL("https://example.invalid/login?password=visible")
    Request.Builder().url("https://example.invalid/data?api_key=abc&q=x").build()
    client.get("https://example.invalid/api?access_token=abc")
    URL("https://example.invalid/search?q=public")
    client.get("https://example.invalid/page?page=2&sort=name")
    println("https://example.invalid/login?password=visible")
}
