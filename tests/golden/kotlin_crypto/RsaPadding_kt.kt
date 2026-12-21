import javax.crypto.Cipher

fun legacy(): Cipher {
    return Cipher.getInstance("RSA/ECB/PKCS1Padding")
}

fun oaep(): Cipher {
    return Cipher.getInstance("RSA/ECB/OAEPWithSHA-256AndMGF1Padding")
}

fun symmetric(): Cipher {
    return Cipher.getInstance("AES/CBC/PKCS5Padding")
}

fun misleading(): Cipher {
    return OtherCipher.getInstance("RSA/ECB/PKCS1Padding")
}
