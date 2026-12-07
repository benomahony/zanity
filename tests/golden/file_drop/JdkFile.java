class JdkFile {
    void drop() throws java.io.IOException {
        new java.io.FileInputStream("example.txt");
    }
    void managed() throws java.io.IOException {
        try (var input = new java.io.FileInputStream("example.txt")) {
            input.read();
        }
    }
    java.io.InputStream transfer() throws java.io.IOException {
        return new java.io.FileInputStream("example.txt");
    }
    void borrowed(java.io.FileDescriptor shared) {
        new java.io.FileInputStream(shared);
    }
}
