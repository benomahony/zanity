using System;
class Fallback {
    int[] Empty() {
        try { return Load(); }
        catch (Exception err) { return new int[] {}; } // expect empty
    }
    int[] Fabricated() {
        try { return Load(); }
        catch (Exception err) { return new int[] {2}; } // expect fabricated
    }
    int[] Mixed(int value) {
        try { return Load(); }
        catch (Exception err) { return new int[] {value, 2}; }
    }
    int[] Load() { return new int[] {}; }
}
