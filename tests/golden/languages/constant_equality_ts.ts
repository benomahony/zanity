import assert from "node:assert";
export function differentArray() {
  const value = [];
  assert(value === []);
}
export function differentObject() {
  const value = {};
  assert(value == {});
}
export function changingTemplate(next: () => number) {
  const value = `${next()}`;
  assert(value === `${next()}`);
}
export function scalar() {
  const value = 7;
  assert(value === 7);
}
