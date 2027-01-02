import org.junit.jupiter.api.Assertions.assertTrue

class UndocumentedTest {
    @Test
    fun totalWithoutDocs() {
        val a0 = 0
        val a1 = 1
        val a2 = 2
        val a3 = 3
        val a4 = 4
        val a5 = 5
        val a6 = 6
        val a7 = 7
        val a8 = 8
        val a9 = 9
        val a10 = 10
        val a11 = 11
        val a12 = 12
        val a13 = 13
        val a14 = 14
        val a15 = 15
        val a16 = 16
        val a17 = 17
        val a18 = 18
        val a19 = 19
        assertTrue(a0 < a19, "expected the steps to grow")
    }

    /** Each step adds one, so the last is the largest. */
    @Test
    fun totalWithComment() {
        val a0 = 0
        val a1 = 1
        val a2 = 2
        val a3 = 3
        val a4 = 4
        val a5 = 5
        val a6 = 6
        val a7 = 7
        val a8 = 8
        val a9 = 9
        val a10 = 10
        val a11 = 11
        val a12 = 12
        val a13 = 13
        val a14 = 14
        val a15 = 15
        val a16 = 16
        val a17 = 17
        val a18 = 18
        val a19 = 19
        assertTrue(a0 < a19, "expected the steps to grow")
    }

    @Test
    fun `Given steps that grow - Expect the last to be the largest`() {
        val b0 = 0
        val b1 = 1
        val b2 = 2
        val b3 = 3
        val b4 = 4
        val b5 = 5
        val b6 = 6
        val b7 = 7
        val b8 = 8
        val b9 = 9
        val b10 = 10
        val b11 = 11
        val b12 = 12
        val b13 = 13
        val b14 = 14
        val b15 = 15
        val b16 = 16
        val b17 = 17
        val b18 = 18
        val b19 = 19
        assertTrue(b0 < b19, "expected the steps to grow")
    }
}
