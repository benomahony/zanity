class Main {
  static void generate() throws java.io.IOException {
java.nio.file.Files.writeString(java.nio.file.Path.of("assets/java.svg"), "<svg/>");
java.nio.file.Files.writeString(java.nio.file.Path.of("assets/linked-java.svg"), "<svg/>");
  }
}
