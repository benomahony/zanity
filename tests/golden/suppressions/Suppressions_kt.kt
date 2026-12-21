@file:Suppress("unused")

package demo

@Suppress("UNCHECKED_CAST")
fun cast(value: Any): List<String> {
    return value as List<String>
}

@kotlin.Suppress("UNUSED_PARAMETER")
fun ignored(value: Int): Int {
    return 1
}

fun legacy(value: Int): Int {
    return value // NOSONAR
}

// ktlint-disable no-wildcard-imports
@Deprecated("use honest")
fun honest(): Int {
    return 1
}
