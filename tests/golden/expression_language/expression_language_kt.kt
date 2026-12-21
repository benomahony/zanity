import org.springframework.expression.ExpressionParser

class ExpressionLanguageKt {
    fun parse(parser: ExpressionParser, expression: String) {
        parser.parseExpression(expression)
    }

    fun parseFixed(parser: ExpressionParser, expression: String) {
        parser.parseExpression("account.active")
    }

    fun parseSelected(parser: ExpressionParser) {
        val expression = "account.active"
        parser.parseExpression(expression)
    }
}
