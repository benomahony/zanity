package demo

class Checkout {
    fun pause() {
        android.os.Debug.waitForDebugger()
    }

    fun inspect() {
        Debug.waitForDebugger()
        Thread.dumpStack()
    }

    fun quiet(task: Runnable) {
        waitForDebugger()
        Thread.sleep(10)
        task.dumpStack()
        Debugger.waitForDebugger()
    }

    private fun waitForDebugger() {}
}
