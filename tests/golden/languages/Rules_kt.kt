class Rules {
    fun countdown(n: Int): Int {
        return countdown(n - 1)
    }

    fun spin() {
        while (true) {}
        do {} while (true)
    }

    fun bounded(items: List<Int>) {
        for (item in items) {
            println(item)
        }
        var i = 0
        while (i < items.size) { i++ }
    }

    fun many(a: Int, b: Int, c: Int, d: Int, e: Int): Int {
        return a + b + c + d + e
    }

    fun forward(x: Int): Int {
        return target(x)
    }

    fun forwardShort(x: Int) = target(x)

    fun ignore() {
        try {
            work()
        } catch (e: Exception) {}
    }

    fun four(a: Int, b: Int, c: Int, d: Int): Int {
        return a + b + c + d
    }

    fun fixed(x: Int) = target(x, 1)

    fun other(n: Int): Int {
        return helper(n - 1)
    }
}

interface Mapper {
    fun toChange(x: Int): Int
}

class OverridingMapper : Mapper {
    override fun toChange(x: Int): Int {
        return target(x)
    }
}

actual fun forwardPlatform(x: Int): Int {
    return target(x)
}
