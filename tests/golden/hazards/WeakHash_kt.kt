import com.google.common.hash.Hashing
import java.security.MessageDigest
import org.apache.commons.codec.digest.DigestUtils

fun weakCommons(text: String): String {
    return DigestUtils.md5Hex(text)
}

fun weakCommonsSha1(text: String): String {
    return DigestUtils.sha1Hex(text)
}

fun weakGuava(text: String): String {
    return Hashing.md5().hashString(text, Charsets.UTF_8).toString()
}

fun strongCommons(text: String): String {
    return DigestUtils.sha256Hex(text)
}

fun strongGuava(text: String): String {
    return Hashing.sha256().hashString(text, Charsets.UTF_8).toString()
}

fun strongDigest(data: ByteArray): ByteArray {
    return MessageDigest.getInstance("SHA-256").digest(data)
}
