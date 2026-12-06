import assert from "node:assert/strict";

export function localConversion(value) {
  const text = String(value);
  assert(typeof text === "string", "the custom converter must return text");
  return text;
}

// This declaration is hoisted and is not the built-in conversion.
function String(value) {
  return value;
}

export function callsUnknownConstructor(convert, value) {
  const text = convert(value);
  assert(typeof text === "string", "the unknown converter must return text");
}
