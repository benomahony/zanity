package main

func legacy(claims jwt.Claims) {
	rsa.GenerateKey(rand.Reader, 3072)
	ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	ecdh.X25519().GenerateKey(rand.Reader)
	jwt.NewWithClaims(jwt.SigningMethodRS256, claims)
}

func legacyTLS() *tls.Config {
	return &tls.Config{CurvePreferences: []tls.CurveID{tls.X25519, tls.X25519MLKEM768}}
}

func migrated(claims jwt.Claims) {
	mlkem.GenerateKey768()
	sha256.Sum256([]byte("payload"))
	jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
}
