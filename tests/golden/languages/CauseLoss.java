class CauseLoss {
  void loses() {
    try { load(); }
    catch (IllegalStateException original) { throw new RuntimeException("loading failed"); }
  }
  void links() {
    try { load(); }
    catch (IllegalStateException original) { throw new RuntimeException("loading failed", original); }
  }
  void reraises() {
    try { load(); }
    catch (IllegalStateException original) { throw original; }
  }
  void load() {}
}
