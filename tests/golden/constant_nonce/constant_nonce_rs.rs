fn encrypt(cipher: &Aes256Gcm, plaintext: &[u8]) {
    let nonce = Nonce::from_slice(b"unique nonce");
    cipher.encrypt(nonce, plaintext);
}

fn encrypt_zeroed(cipher: &Aes256Gcm, plaintext: &[u8]) {
    let nonce = Nonce::from_slice(&[0u8; 12]);
    cipher.encrypt(nonce, plaintext);
}

fn seal(key: &LessSafeKey, in_out: &mut Vec<u8>) {
    let nonce = Nonce::assume_unique_for_key([0u8; 12]);
    key.seal_in_place_append_tag(nonce, Aad::empty(), in_out);
}

fn encrypt_fresh(cipher: &Aes256Gcm, plaintext: &[u8], fresh: &[u8]) {
    let nonce = Nonce::from_slice(fresh);
    cipher.encrypt(nonce, plaintext);
}

fn seal_counted(key: &LessSafeKey, in_out: &mut Vec<u8>, counter: [u8; 12]) {
    let nonce = Nonce::assume_unique_for_key(counter);
    key.seal_in_place_append_tag(nonce, Aad::empty(), in_out);
}
