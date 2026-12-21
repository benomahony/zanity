import javax.crypto.spec.IvParameterSpec
import org.bouncycastle.crypto.params.ParametersWithIV

fun zeroed(): IvParameterSpec {
    return IvParameterSpec(ByteArray(16))
}

fun listed(): IvParameterSpec {
    return IvParameterSpec(byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))
}

fun hexed(): IvParameterSpec {
    return IvParameterSpec(byteArrayOf(0x01.toByte(), 0x02, 0x03.toByte()))
}

fun literal(): IvParameterSpec {
    return IvParameterSpec("0123456789abcdef".toByteArray())
}

fun literalCharset(): IvParameterSpec {
    return IvParameterSpec("0123456789abcdef".toByteArray(Charsets.UTF_8))
}

fun bouncy(key: ByteArray): ParametersWithIV {
    return ParametersWithIV(null, ByteArray(16))
}

fun fresh(random: java.security.SecureRandom): IvParameterSpec {
    val iv = ByteArray(16)
    random.nextBytes(iv)
    return IvParameterSpec(iv)
}

fun received(iv: ByteArray): IvParameterSpec {
    return IvParameterSpec(iv)
}

fun derived(user: String): IvParameterSpec {
    return IvParameterSpec("$user-iv".toByteArray())
}

fun mixed(random: Int): IvParameterSpec {
    return IvParameterSpec(byteArrayOf(1, random.toByte()))
}

fun other(): Any {
    return OtherSpec(ByteArray(16))
}
