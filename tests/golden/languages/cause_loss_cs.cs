using System;
class CauseLoss {
  void Loses() {
    try { Load(); }
    catch (InvalidOperationException original) { throw new Exception("loading failed"); }
  }
  void Links() {
    try { Load(); }
    catch (InvalidOperationException original) { throw new Exception("loading failed", original); }
  }
  void Reraises() {
    try { Load(); }
    catch (InvalidOperationException original) { throw; }
  }
  void Load() {}
}
