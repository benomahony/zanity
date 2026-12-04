class QuantumVulnerable {
    void legacy() throws Exception {
        KeyPairGenerator.getInstance("RSA");
        Signature.getInstance("SHA256withECDSA");
        KeyAgreement.getInstance("ECDH");
    }

    void migrated() throws Exception {
        KeyPairGenerator.getInstance("ML-KEM-768");
        Signature.getInstance("ML-DSA");
        Cipher.getInstance("AES/GCM/NoPadding");
    }
}
