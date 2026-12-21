import com.github.jknack.handlebars.Handlebars

class RawHtmlKt {
    fun mark(html: String) = Handlebars.SafeString(html)

    fun markImported(html: String) {
        SafeString(html)
    }

    fun markFixed(html: String) {
        SafeString("<b>fixed</b>")
    }

    fun markLocal() {
        val html = "<b>fixed</b>"
        SafeString(html)
    }

    fun markPlainText(html: String) {
        println(html)
    }
}
