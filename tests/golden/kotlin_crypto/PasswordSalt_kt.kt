import javax.crypto.spec.PBEKeySpec

fun derive(password: CharArray): PBEKeySpec {
    return PBEKeySpec(password, "shared-salt".toByteArray(), 65536, 256)
}

fun deriveCharset(password: CharArray): PBEKeySpec {
    return PBEKeySpec(password, "shared-salt".toByteArray(Charsets.UTF_8), 65536, 256)
}

fun deriveZeros(password: CharArray): PBEKeySpec {
    return PBEKeySpec(password, ByteArray(16), 65536, 256)
}

fun deriveSalted(password: CharArray, salt: ByteArray): PBEKeySpec {
    return PBEKeySpec(password, salt, 65536, 256)
}

fun derivePerUser(password: CharArray, user: String): PBEKeySpec {
    return PBEKeySpec(password, user.toByteArray(), 65536, 256)
}

fun deriveTemplated(password: CharArray, user: String): PBEKeySpec {
    return PBEKeySpec(password, "salt-$user".toByteArray(), 65536, 256)
}
