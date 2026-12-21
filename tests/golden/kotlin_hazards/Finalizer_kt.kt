class FinalizerKt {
    fun flagged(thing: Resource) {
        thing.finalize()
    }

    fun quiet(thing: Resource) {
        thing.close()
    }

    protected fun finalize() {
        println("releasing")
    }
}
