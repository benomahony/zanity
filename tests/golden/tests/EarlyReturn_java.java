import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

class EarlyReturn {
    Integer findPort(String key) {
        return key.equals("https") ? 443 : null;
    }

    @Test
    void portOnlyIfPresent() {
        String key = "https";
        Integer port = findPort(key);
        if (port == null) {
            return;
        }
        assertEquals(Integer.valueOf(443), port);
    }

    @Test
    void portMustExist() {
        Integer port = findPort("https");
        assertEquals(Integer.valueOf(443), port);
    }

    @Test
    void unrelatedCheck() {
        String key = "https";
        Integer port = findPort(key);
        if (port != null) {
            assertEquals("https", key);
        }
    }

    @Test
    void explicitSkip() {
        Integer port = findPort("https");
        assumeTrue(port != null, "https configuration unavailable");
        assertEquals(Integer.valueOf(443), port);
    }
}
