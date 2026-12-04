func legacy() {
    _ = P256.Signing.PrivateKey()
    _ = Curve25519.KeyAgreement.PrivateKey()
}

func migrated() throws {
    _ = try MLKEM768.PrivateKey()
    _ = try MLDSA65.PrivateKey()
}
