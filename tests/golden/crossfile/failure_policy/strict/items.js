function empty() {
  try { return load(); }
  catch (err) { return []; } // expect empty
}
function fabricated() {
  try { return load(); }
  catch (err) { return {items: [2]}; } // expect fabricated
}
function visibleDegradation() {
  try { return load(); }
  catch (err) { return {degraded: true, items: []}; }
}
function mixed(cached) {
  try { return load(); }
  catch (err) { return [cached, 2]; }
}
function legitimate() { return []; }
