package sample

digests :: proc(ctx: ^md5.Context, sha: ^sha1.Context) {
	md5.init(ctx) // want: weak-hash
	sha1.init(sha) // want: weak-hash
	sha2.init_256(&other)
}

keys :: proc() {
	ed25519.private_key_generate(&signing) // want: quantum-vulnerable-crypto
	ecdh.private_key_generate(&exchange, .SECP256R1) // want: quantum-vulnerable-crypto
	rsa.private_key_generate(&both) // want: quantum-vulnerable-crypto
	mlkem.decapsulation_key_generate(&safe, .ML_KEM_768)
}

generators :: proc() {
	state: rand.PCG_Random_State
	token_generator := rand.pcg_random_generator(&state) // want: weak-random
	rand.reset(42) // want: constant-random-seed
	rand.reset(seed_from_system())
}

seals :: proc(dst, tag, key, iv, aad, text: []byte) {
	aead.seal_oneshot(.AES_GCM_256, dst, tag, key, []byte{0, 1, 2, 3}, aad, text) // want: constant-aead-nonce
	aead.seal_oneshot(.AES_GCM_256, dst, tag, key, iv, aad, text)
}

derives :: proc(password, salt, dst: []byte) {
	pbkdf2.derive(.SHA256, password, []byte{1, 2, 3, 4}, 600_000, dst) // want: constant-password-salt
	argon2id.derive(&argon2id.PARAMS_OWASP, password, transmute([]byte)string("salt"), dst) // want: constant-password-salt
	pbkdf2.derive(.SHA256, password, salt, 600_000, dst)
}

connects :: proc(socket: net.TCP_Socket) {
	tls.client_handshake(socket, "example.com", unsafe_skip_verify = true) // want: tls-verification-disabled
	tls.client_handshake(socket, "example.com", unsafe_skip_verify = false)
	config := tls.Config{unsafe_skip_verify = true} // want: tls-verification-disabled
}

shells :: proc(command: cstring, script: string) {
	libc.system(command) // want: shell-command
	libc.system("ls")
	os.process_exec({command = {"sh", "-c", script}}, context.allocator) // want: shell-command
	os.process_exec({command = []string{"bash", "-lc", script}}, context.allocator) // want: shell-command
	os.process_exec({command = {"sh", "-c", "ls"}}, context.allocator)
	os.process_exec({command = {"git", "log", script}}, context.allocator)
}

secrets :: proc(password: string) {
	api_key := "hunter2-prod-9f8e7d" // want: hardcoded-secret
	log.infof("signing in with %s", password) // want: secret-in-log
	libc.tmpnam(nil) // want: insecure-temp-file
}

addresses :: proc() {
	client.get("http://localhost:8080/orders")
	client.get("http://api.example.com/orders") // want: cleartext-http
	client.get("https://user:hunter2@example.com/orders")
	client.get("http://user:hunter2@example.com/orders") // want: cleartext-credential-url, cleartext-http
	client.get("https://example.com/orders?token=abc123") // want: sensitive-query-string
}

signature_name :: proc(kind: Signature_Kind) -> string {
	switch kind {
	case .ECDSA_P256:
		return "elliptic"
	case .ML_DSA_65:
		return "lattice"
	}
	return "unknown"
}
