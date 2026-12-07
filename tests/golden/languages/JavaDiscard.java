final class JavaDiscard {
    static final class Changes {
        Changes(String path) {}
        void delete() {}
    }
    static void discard(String path) {
        new java.io.File(path).delete();
    }
    static boolean propagate(String path) {
        return new java.io.File(path).delete();
    }
    static void checked(String path) {
        if (!new java.io.File(path).delete()) {
            throw new IllegalStateException("delete failed");
        }
    }
    static void lookalike(String path) {
        new Changes(path).delete();
    }
}
