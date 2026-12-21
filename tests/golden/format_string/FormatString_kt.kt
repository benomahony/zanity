fun unsafe(format: String, value: Any): String {
    return String.format(format, value)
}

fun safe(format: String, value: Any): String {
    return String.format("%s: %s", format, value)
}

fun printed(template: String, value: Any) {
    System.out.printf(template, value)
}
