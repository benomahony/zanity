fun readConfig(path: String): String {
    try {
        return load(path)
    } catch (e: Exception) {
    }
    return ""
}

fun readQuietly(path: String): String {
    try {
        return load(path)
    } catch (e: Exception) {
        // The file is optional.
    }
    return ""
}

fun readLogged(path: String): String {
    try {
        return load(path)
    } catch (e: Exception) {
        log(e)
    }
    return ""
}
