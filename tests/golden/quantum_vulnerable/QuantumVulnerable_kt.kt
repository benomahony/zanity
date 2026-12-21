import java.security.KeyPairGenerator
import java.security.Signature
import javax.crypto.Cipher
import javax.crypto.KeyAgreement

fun legacy() {
    KeyPairGenerator.getInstance("RSA")
    Signature.getInstance("SHA256withECDSA")
    KeyAgreement.getInstance("ECDH")
}

fun migrated() {
    KeyPairGenerator.getInstance("ML-KEM-768")
    Signature.getInstance("ML-DSA")
    Cipher.getInstance("AES/GCM/NoPadding")
}

fun unrelated() {
    OtherGenerator.getInstance("RSA")
}
