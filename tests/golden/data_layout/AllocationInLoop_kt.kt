fun total(rows: List<IntArray>): Int {
    var sum = 0
    for (row in rows) {
        val copy = row.copyOf()
        sum += copy.size
    }
    return sum
}

fun scratch(count: Int): Int {
    var sum = 0
    var index = 0
    while (index < count) {
        val buffer = IntArray(index)
        sum += buffer.size
        index++
    }
    return sum
}

fun label(value: Int): String {
    return String.format("%d", value)
}

fun sizes(rows: List<IntArray>): List<Int> {
    val result = ArrayList<Int>(rows.size)
    for (row in rows.toList()) {
        result.add(row.size)
    }
    return result
}

fun widths(rows: List<IntArray>): Int {
    var sum = 0
    for (row in rows) {
        sum += row.size
    }
    return sum
}
