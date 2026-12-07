import java.util.concurrent.TimeUnit;

class UnboundedSubprocess {
    int unbounded() throws Exception {
        return new java.lang.ProcessBuilder("true").start().waitFor();
    }

    boolean bounded() throws Exception {
        return new java.lang.ProcessBuilder("true").start().waitFor(1, TimeUnit.SECONDS);
    }

    Object lookalike() {
        return new Worker().start().waitFor();
    }

    static class Worker {
        Worker start() { return this; }
        Object waitFor() { return null; }
    }
}
