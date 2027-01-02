object Delegating {
    fun String.info(id: String) {
        this.info { id }
    }

    fun clear(klass: Class<*>): Unit = clear(klass.simpleName)

    fun clear(name: String) {
        println(name)
    }

    fun report(finding: Int, message: String) {
        val shifted = finding + 1
        report(Finding(shifted))
    }

    fun wrap(value: String, other: Int) {
        val joined = value + other
        wrap(joined)
    }

    fun challenge(redirect: Int) {
        challenge(redirect.toString())
    }

    fun challenge(redirect: String) {
        challenge { println(redirect) }
    }
}

object DefaultedExtension {
    interface Store {
        fun store(url: String, data: Int)
    }

    fun Store.store(response: String, keys: Int, shared: Boolean = false): Int {
        store(response, keys)
        return keys
    }
}

object Factory {
    class Client(val label: String)

    fun Client(retries: Int = 1): Client = Client(retries.toString())
}

object ExtensionSelfCall {
    fun String.shout(times: Int): String = if (times == 0) this else this.shout(times - 1)
}

object Recursive {
    fun walk(depth: Int): Int = if (depth == 0) 0 else walk(depth - 1)

    fun gather(count: Int, step: Int = 1): Int {
        return if (count <= 0) 0 else gather(count - step)
    }

    fun total(vararg parts: Int): Int = if (parts.size < 2) 0 else total(parts[0], parts[1])

    fun loop() = loop()

    fun countdown(n: Int): Int = countdown(n - 1)

    fun render(encoding: String): String = render()

    fun render(): String = render("utf8")
}
