class InfiniteQueue_java {
    Object unbounded() {
        return new java.util.concurrent.ConcurrentLinkedQueue<String>();
    }

    Object bounded() {
        return new java.util.concurrent.LinkedBlockingQueue<String>(16);
    }

    Object differentApi() {
        return new FixtureQueue<String>();
    }

    static class FixtureQueue<T> {}
}
