import kotlin.system.exitProcess

class Hazards {
    fun flagged(x: Long) {
        val d = System.currentTimeMillis() - x
        exitProcess(1)
    }

    fun flaggedJava() {
        System.exit(1)
    }

    fun quiet(x: Long) {
        val d = System.nanoTime() - x
        println(d)
    }
}
