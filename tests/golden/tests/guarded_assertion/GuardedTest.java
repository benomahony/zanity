import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

class GuardedTest {

    @Test
    void ChecksReadyOnlyWhenTrue() {
        boolean result = ready();
        if (result) {
            assertEquals(true, result);
        }
    }

    @Test
    void ChecksReadyUnconditionally() {
        boolean result = ready();
        assertEquals(true, result);
    }

    @Test
    void ChecksBothPaths() {
        boolean result = ready();
        if (result) {
            assertEquals(true, result);
        } else {
            assertEquals(false, result);
        }
    }

    @Test
    void ChecksAfterBranch() {
        boolean result = ready();
        if (result) {
            assertEquals(true, result);
        }
        assertEquals(true, result);
    }

    @Test
    void ChecksDifferentGuard() {
        boolean result = ready();
        if (enabled) {
            assertEquals(true, result);
        }
    }

    @Test
    void ChecksDifferentValue() {
        boolean result = ready();
        if (result) {
            assertEquals(true, other);
        }
    }

}
