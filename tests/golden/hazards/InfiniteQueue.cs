class InfiniteQueue {
    object Unbounded() {
        return global::System.Threading.Channels.Channel.CreateUnbounded<int>();
    }

    object Bounded() {
        return global::System.Threading.Channels.Channel.CreateBounded<int>(16);
    }

    object DifferentApi() {
        return FixtureChannel.CreateUnbounded<int>();
    }

    static class FixtureChannel {
        public static object CreateUnbounded<T>() { return new object(); }
    }
}
