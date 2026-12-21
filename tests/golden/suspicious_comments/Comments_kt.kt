package demo

/* BUG: this accepts expired credentials. */
fun authenticate(token: String): Boolean {
    return token.isNotEmpty()
}

// FIXME: handle the empty list
fun first(items: List<String>): String? {
    return items.firstOrNull()
}

// The debugger and bugfix metadata are not defect markers.
fun quiet(): Boolean {
    return true
}
