import java.io.File
import java.io.FileInputStream
import java.nio.file.Files
import java.nio.file.Path

fun readConfig(path: Path): String {
    return Files.readString(path)
}

fun openStream(path: String): FileInputStream {
    return FileInputStream(path)
}

fun locate(path: String): File {
    return File(path)
}

fun save(target: File, text: String) {
    target.writeText(text)
}

fun readFixed(): String {
    return Files.readString(Path.of("data/config.json"))
}

fun locateFixed(): File {
    return File("data/config.json")
}

fun locateLocal(): File {
    val local = "data/config.json"
    return File(local)
}

fun locateChecked(path: String): File {
    val root = File("/srv/data").canonicalFile
    val resolved = root.resolve(path).canonicalFile
    require(resolved.startsWith(root))
    return File(resolved.path)
}
