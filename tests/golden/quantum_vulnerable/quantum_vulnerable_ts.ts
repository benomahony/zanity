function legacy(payload: object, key: string) {
  crypto.generateKeyPairSync("rsa", { modulusLength: 3072 });
  jwt.sign(payload, key, { algorithm: "RS256" });
  crypto.createECDH("prime256v1");
}

function migrated(payload: object, key: string) {
  crypto.generateKeyPairSync("ml-kem-768");
  jwt.sign(payload, key, { algorithm: "HS256", expiresIn: "1h" });
  crypto.generateKeyPairSync("ml-dsa-65", { privateKeyEncoding: { type: "pkcs8", format: "pem", cipher: "aes-256-cbc", passphrase: "rsa" } });
}
