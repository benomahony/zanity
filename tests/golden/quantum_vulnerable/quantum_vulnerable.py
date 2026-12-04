def legacy_keys(payload, key):
    rsa.generate_private_key(public_exponent=65537, key_size=3072)
    ec.generate_private_key(ec.SECP256R1())
    x25519.X25519PrivateKey.generate()
    Ed25519PrivateKey.generate()
    RSA.generate(3072)
    jwt.encode(payload, key, algorithm="RS256")
    jwk.JWK.generate(kty="RSA", size=3072)


def migrated_keys(payload, key):
    mlkem.MLKEM768PrivateKey.generate()
    mldsa.MLDSA65PrivateKey.generate()
    hashlib.sha256(b"payload")
    jwt.encode(payload, key, algorithm="HS256")
    jwk.JWK.generate(kty="oct", size=256, kid="rsa")
