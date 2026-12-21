class Finding(val line: Int)

class Store(val rows: Int)

fun sortFindings(found: List<Finding>): Int = found.size

fun countFindings(store: Store): Int = store.rows

fun dropFinding() {}
