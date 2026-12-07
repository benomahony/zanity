function loses() {
  try { load(); }
  catch (original) { throw new Error("loading failed"); }
}
function links() {
  try { load(); }
  catch (original) { throw new Error("loading failed", { cause: original }); }
}
function reraises() {
  try { load(); }
  catch (original) { throw original; }
}
