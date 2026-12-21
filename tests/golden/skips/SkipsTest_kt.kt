import org.junit.jupiter.api.Disabled
import org.junit.jupiter.api.Test

class SkipsTest {
    @Disabled
    @Test
    fun off() {}

    @Disabled("flaky")
    @Test
    fun offWithReason() {}

    @Test
    fun on() {}
}
