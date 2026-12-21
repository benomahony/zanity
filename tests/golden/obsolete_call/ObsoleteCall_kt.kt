class ObsoleteCallKt {
    fun finalizeNow() {
        System.runFinalization()
        Runtime.getRuntime().runFinalization()
        System.runFinalizersOnExit(true)
    }

    fun supported() {
        System.gc()
    }

    fun unrelated(system: SystemFacade) {
        system.runFinalization()
    }
}
