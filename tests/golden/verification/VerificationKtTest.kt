class VerificationTest {
    @Test
    fun savesTheOrder() {
        service.save(order)
        verify { repository.save(order) }
        coVerify { repository.load(order) }
        verify(exactly = 1) { repository.save(order) }
        assertEquals(1, service.count())
    }

    fun helper() {
        verify { repository.save(order) }
    }
}
