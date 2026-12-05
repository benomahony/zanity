import javax.crypto.spec.PBEKeySpec;

class Keys {
    PBEKeySpec derive(char[] password) {
        return new PBEKeySpec(password, "shared-salt".getBytes(), 65536, 256);
    }

    PBEKeySpec deriveSalted(char[] password, byte[] salt) {
        return new PBEKeySpec(password, salt, 65536, 256);
    }

    PBEKeySpec derivePerUser(char[] password, String user) {
        return new PBEKeySpec(password, user.getBytes(), 65536, 256);
    }

    PBEKeySpec deriveRepeated(char[] password, int times) {
        return new PBEKeySpec(password, "salt".repeat(times).getBytes(), 65536, 256);
    }
}
