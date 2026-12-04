class Keys
{
    void Legacy()
    {
        var rsa = RSA.Create(3072);
        var ecdsa = ECDsa.Create();
        var signing = SecurityAlgorithms.RsaSha256;
    }

    void Migrated()
    {
        var kem = MLKem.GenerateKey(MLKemAlgorithm.MLKem768);
    }
}
