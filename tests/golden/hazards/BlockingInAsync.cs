class BlockingInAsync {
    async System.Threading.Tasks.Task Blocked() {
        global::System.Threading.Thread.Sleep(500);
        await System.Threading.Tasks.Task.Yield();
    }

    async System.Threading.Tasks.Task Offloaded() {
        await System.Threading.Tasks.Task.Run(() => global::System.Threading.Thread.Sleep(500));
    }

    async System.Threading.Tasks.Task Zero() {
        global::System.Threading.Thread.Sleep(0);
        await System.Threading.Tasks.Task.Yield();
    }

    void Synchronous() {
        global::System.Threading.Thread.Sleep(500);
    }

    async System.Threading.Tasks.Task Timer() {
        await System.Threading.Tasks.Task.Delay(500);
    }

    async System.Threading.Tasks.Task Lookalike() {
        FixtureThread.Sleep(500);
        await System.Threading.Tasks.Task.Yield();
    }

    static class FixtureThread {
        public static void Sleep(int unused) {}
    }
}
