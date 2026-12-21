class DoublesTest {
    private val repository = mockk<Repository>()

    @Test
    fun savesTheOrder() {
        mockkStatic(Clock::class)
        val spied = spyk(service)
        service.save(order)
    }

    fun helper() {
        val plain = Repository()
        service.save(order)
    }
}
