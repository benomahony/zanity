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

// A match arm's pattern asks which algorithm a value is and chooses none.
fn algorithm_name(algorithm: Algorithm) -> &'static str {
    match algorithm {
        Algorithm::RS256 => "rsa",
        _ => "other",
    }
}
