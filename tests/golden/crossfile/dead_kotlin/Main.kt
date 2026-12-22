class Ledger {
    fun total(items: List<Int>): Int {
        var sum = 0
        for (item in items) {
            sum += scaled(item)
        }
        return sum
    }

    private fun scaled(value: Int): Int {
        return value * 2
    }

    private fun neverUsed(value: Int): Int {
        return value + 1
    }

    fun publicButUnused(): Int {
        return 1
    }

    override fun toString(): String {
        return "Ledger"
    }
}

private class Orphan

internal fun internalHelper(): Int {
    return 2
}

fun main() {
    val ledger = Ledger()
    println(ledger.total(listOf(1, 2, 3)))
}

class Registry {
    companion object Factory {
        const val LIMIT = 3
    }

    @Deprecated("kept for callers")
    private fun annotatedHelper(): Int {
        return 4
    }
}

internal class SettingsSpec {
    @BeforeEach
    fun prepare() {
        println("prepare")
    }
}
