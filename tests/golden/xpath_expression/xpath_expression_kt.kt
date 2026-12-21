import javax.xml.xpath.XPath

class XPathExpressionKt {
    fun compile(xpath: XPath, expression: String) {
        xpath.compile(expression)
    }

    fun evaluate(xpath: XPath, expression: String, document: Any) {
        xpath.evaluate(expression, document)
    }

    fun compileFixed(xpath: XPath, expression: String) {
        xpath.compile("/users/user")
    }

    fun compileLocal(xpath: XPath) {
        val expression = "/users/user"
        xpath.compile(expression)
    }

    fun evaluateFixed(xpath: XPath, expression: String, document: Any) {
        xpath.evaluate("/users/user", document)
    }

    fun evaluateDocument(xpath: XPath, document: Any) {
        xpath.evaluate("/users/user", document)
    }
}
