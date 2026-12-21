fun nested(x: Int): Int {
    if (x > 0) {
        if (x > 1) {
            if (x > 2) {
                if (x > 3) {
                    if (x > 4) {
                        return x
                    }
                }
            }
        }
    }
    return 0
}

fun mixed(items: List<Int>): Int {
    var total = 0
    for (item in items) {
        when {
            item > 0 -> {
                try {
                    while (total < item) {
                        total += item
                    }
                } catch (e: IllegalStateException) {
                    total = 0
                }
            }
        }
    }
    return total
}

fun bounded(x: Int): Int {
    if (x > 0) {
        if (x > 1) {
            if (x > 2) {
                if (x > 3) {
                    return x
                }
            }
        }
    }
    return 0
}

fun chained(x: Int): Int {
    if (x == 0) {
        return 0
    } else if (x == 1) {
        return 1
    } else if (x == 2) {
        return 2
    } else if (x == 3) {
        return 3
    } else if (x == 4) {
        return 4
    } else if (x == 5) {
        return 5
    }
    return x
}

fun small(x: Int): Int {
    return x + 1
}
