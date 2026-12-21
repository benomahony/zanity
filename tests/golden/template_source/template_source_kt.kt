import com.github.jknack.handlebars.Handlebars
import io.pebbletemplates.pebble.PebbleEngine

class TemplateSourceKt {
    fun compile(handlebars: Handlebars, source: String) {
        handlebars.compileInline(source)
    }

    fun literal(engine: PebbleEngine, source: String) {
        engine.getLiteralTemplate(source)
    }

    fun compileFixed(handlebars: Handlebars, source: String) {
        handlebars.compileInline("Hello {{name}}")
    }

    fun compileLocal(handlebars: Handlebars) {
        val source = "Hello {{name}}"
        handlebars.compileInline(source)
    }

    fun compileNamed(engine: PebbleEngine, name: String) {
        engine.getTemplate(name)
    }
}
