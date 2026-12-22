import java.net.URL

fun fetch() {
    URL("http://user:pass@example.invalid/data")
    URL("https://user:pass@example.invalid/data")
    URL("http://user@example.invalid/data")
    URL("http://localhost/data?token=secret")
    println("http://user:pass@example.invalid/data")
}
