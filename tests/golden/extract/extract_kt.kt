class Order(val paid: Boolean, val amount: Double)

fun report(orders: List<Order>, rate: Double): Double {
    var paid = 0
    var total = 0.0
    for (o in orders) {
        if (o.paid) {
            paid++
            total += o.amount * rate
        }
    }
    println("Report")
    println("======")
    println("paid: $paid")
    println("orders: ${orders.size}")
    println("total: $total")
    val ratio = paid.toDouble() / (orders.size + 1)
    println("ratio: $ratio")
    val notes = mutableListOf<String>()
    if (total > 1000) {
        notes.add("large")
    }
    if (paid < orders.size) {
        notes.add("chase unpaid")
    }
    println(notes)
    println("done")
    println("rate: $rate")
    println("end")
    println("line 0")
    println("line 1")
    println("line 2")
    println("line 3")
    println("line 4")
    println("line 5")
    println("line 6")
    println("line 7")
    println("line 8")
    println("line 9")
    println("line 10")
    println("line 11")
    println("line 12")
    println("line 13")
    println("line 14")
    println("line 15")
    println("line 16")
    println("line 17")
    println("line 18")
    println("line 19")
    println("line 20")
    println("line 21")
    println("line 22")
    println("line 23")
    println("line 24")
    println("line 25")
    println("line 26")
    println("line 27")
    println("line 28")
    println("line 29")
    println()
    return total
}
