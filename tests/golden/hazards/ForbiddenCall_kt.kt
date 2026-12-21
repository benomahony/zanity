import javax.script.ScriptEngine

class Evaluator {
    fun run(engine: ScriptEngine, script: String): Any? {
        return engine.eval(script)
    }

    fun read(engine: ScriptEngine, name: String): Any? {
        return engine.get(name)
    }
}

class Groovy {
    fun run(script: String): Any? {
        return GroovyShell().evaluate(script)
    }
}
