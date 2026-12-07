using System.Collections.Generic;

class SharedModuleState {
    private static readonly Dictionary<string, int> seen = new Dictionary<string, int>();
    private static readonly int[] snapshot = {1};
    private static readonly int[] shadowed = {0};
    private readonly int[] instance = {0};
    private const int immutable = 42;

    static void Remember(string key, int value) { seen[key] = value; }
    static void Discard(string key) { seen.Remove(key); }
    static void Local(int[] shadowed) { shadowed[0] = 1; }
    void Other() { instance[0] = 1; }
    static int Read() { return snapshot[0] + immutable; }
}
