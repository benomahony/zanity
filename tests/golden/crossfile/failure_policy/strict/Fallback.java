class Fallback {
    int[] empty() {
        try { return load(); }
        catch (RuntimeException err) { return new int[] {}; } // expect empty
    }
    int[] fabricated() {
        try { return load(); }
        catch (RuntimeException err) { return new int[] {2}; } // expect fabricated
    }
    int[] mixed(int value) {
        try { return load(); }
        catch (RuntimeException err) { return new int[] {value, 2}; }
    }
    int[] load() { return new int[] {}; }
}
