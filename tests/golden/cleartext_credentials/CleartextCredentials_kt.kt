import java.net.URL

fun fetch(client: HttpClient) {
    URL("http://user:pass@example.invalid/data")
    client.get("http://example.invalid/data?token=secret")
    URL("https://user:pass@example.invalid/data")
    URL("http://user@example.invalid/data")
    URL("http://localhost/data?token=secret")
    println("http://user:pass@example.invalid/data")
}
