import kotlinx.browser.window

fun leave(url: String) {
    window.open(url, "_blank", "width=800")
}

fun leaveSafely(url: String) {
    window.open(url, "_blank", "noopener")
}

fun leaveFixed(url: String) {
    window.open("https://example.invalid", "_blank")
}

fun unrelated(factory: WindowFactory, url: String) {
    factory.open(url, "_blank")
}
