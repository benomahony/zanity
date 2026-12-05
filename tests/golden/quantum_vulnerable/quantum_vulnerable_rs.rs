fn legacy(rng: &mut OsRng) {
    rsa::RsaPrivateKey::new(rng, 3072);
    ed25519_dalek::SigningKey::generate(rng);
    x25519_dalek::EphemeralSecret::random_from_rng(rng);
    Header::new(Algorithm::RS256);
}

fn migrated() {
    MlKem768::generate_keypair();
    SigningKey::<MlDsa65>::generate();
    Header::new(Algorithm::HS256);
}
