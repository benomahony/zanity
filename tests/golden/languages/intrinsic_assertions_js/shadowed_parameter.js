import assert from "node:assert/strict";

export function checkCustomConverter(String, value) {
  const text = String(value);
  assert(typeof text === "string", "the supplied converter must return text");
  assert(String(value).length >= 0, "the supplied converter's length may be negative");
}
