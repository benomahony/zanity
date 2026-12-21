class StorageReadTest {
    @Test
    fun readsRows() {
        val rows = stmt.executeQuery("SELECT id FROM diagrams")
        assertEquals(1, service.count())
    }

    fun seedRows() {
        stmt.executeQuery("SELECT id FROM videos")
    }
}
