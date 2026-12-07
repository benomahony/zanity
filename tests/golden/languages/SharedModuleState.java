import java.util.HashMap;
import java.util.Map;

class SharedModuleState {
    private static final Map<String, Integer> seen = new HashMap<>();
    private static final int[] snapshot = {1};
    private static final int[] shadowed = {0};
    private final int[] instance = {0};
    private static final int immutable = 42;

    static void remember(String key, int value) { seen.put(key, value); }
    static void discard(String key) { seen.remove(key); }
    static void local(int[] shadowed) { shadowed[0] = 1; }
    void other() { instance[0] = 1; }
    static int read() { return snapshot[0] + immutable; }
}
