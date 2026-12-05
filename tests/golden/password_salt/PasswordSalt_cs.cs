using System.Security.Cryptography;
using System.Text;

class Keys
{
    byte[] Derive(string password) => Rfc2898DeriveBytes.Pbkdf2(password, Encoding.UTF8.GetBytes("shared-salt"), 100000, HashAlgorithmName.SHA256, 32);

    byte[] DeriveSalted(string password, byte[] salt) => Rfc2898DeriveBytes.Pbkdf2(password, salt, 100000, HashAlgorithmName.SHA256, 32);

    byte[] DerivePerUser(string password, string user) => Rfc2898DeriveBytes.Pbkdf2(password, Encoding.UTF8.GetBytes(user), 100000, HashAlgorithmName.SHA256, 32);

    Rfc2898DeriveBytes Legacy(string password) => new Rfc2898DeriveBytes(password, Encoding.UTF8.GetBytes("legacy-salt"), 100000, HashAlgorithmName.SHA256);
}
