class Assertions {
    fun none(x: Int): Int {
        return x + 1
    }

    fun one(x: Int): Int {
        assert(x > 0) { "x must be positive" }
        return x + 1
    }

    fun two(x: Int): Int {
        assert(x > 0) { "x must be positive" }
        require(x < 100) { "x must be small" }
        return x + 1
    }

    fun messages(x: Int): Int {
        assert(x > 0)
        assert(x < 100) { "x must be small" }
        require(x != 50) { "x must not be 50" }
        check(x != 60)
        return x
    }

    fun checks(items: MutableList<Int>): Int {
        val ready = 5
        assert(ready == 5) { "ready is five" }
        assert(items.removeAt(0) > 0) { "removes while checking" }
        return ready
    }
}
