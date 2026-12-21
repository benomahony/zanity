import java.net.URI
import java.net.URL

fun fetch(client: HttpClient) {
    URL("http://example.invalid/data")
    URI.create("http://example.invalid/uri")
    Request.Builder().url("http://example.invalid/okhttp").build()
    client.get("http://example.invalid/ktor")
    URL("http://127.0.0.1:8080/health")
    URL("http://localhost:8080/health")
    URI.create("http://[::1]:8080/health")
    URL("https://example.invalid/data")
    Request.Builder().url("https://example.invalid/okhttp").build()
    client.get("https://example.invalid/ktor")
    println("http://example.invalid/not-a-request")
}
