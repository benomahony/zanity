fn encrypt(cipher: &Aes256Gcm, plaintext: &[u8]) {
    let nonce = Nonce::from_slice(b"unique nonce");
    cipher.encrypt(nonce, plaintext);
}

fn encrypt_fresh(cipher: &Aes256Gcm, plaintext: &[u8], fresh: &[u8]) {
    let nonce = Nonce::from_slice(fresh);
    cipher.encrypt(nonce, plaintext);
}
