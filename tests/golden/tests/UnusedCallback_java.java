import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;

class UnusedCallback {
    Integer readPort(String key) {
        return key.equals("https") ? 443 : null;
    }

    @Test
    void checksTheHttpsPort() {
        Runnable check = () -> assertEquals(Integer.valueOf(443), readPort("https"));
    }

    @Test
    void callsTheCheck() {
        Runnable check = () -> assertEquals(Integer.valueOf(443), readPort("https"));
        check.run();
    }

    @Test
    void passesTheCheckToFramework() {
        Runnable check = () -> assertEquals(Integer.valueOf(443), readPort("https"));
        assertDoesNotThrow(check::run);
    }
}
