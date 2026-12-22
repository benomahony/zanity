interface Greeter {
    fun greet(name: String, times: Int)
}

class Parameters : Greeter {
    fun total(prices: List<Int>, currency: String): Int {
        var sum = 0
        for (p in prices) sum += p
        return sum
    }

    fun twice(value: Int): Int {
        val doubled = value * 2
        return doubled
    }

    fun label(name: String, suffix: String, unused: Int): String {
        val base = "hello $name"
        return base + suffix
    }

    override fun greet(name: String, times: Int) {
        println("hi")
        println("bye")
    }

    open fun hook(event: String) {
        println("hook")
        println("done")
    }
}

actual fun platformLabel(name: String, suffix: String, unused: Int): String {
    val base = "hello $name"
    return base + suffix
}
