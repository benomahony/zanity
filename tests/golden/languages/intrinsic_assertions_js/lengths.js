import assert from "node:assert/strict";

export function arrayLength(value) {
  const parts = [value];
  assert(parts.length >= 0, "array length is non-negative");
  return parts;
}

export function stringLength(value) {
  const size = String(value).length;
  assert(0 <= size, "string length is non-negative");
  return size;
}

export function inlineLength(items, value) {
  assert([value, ...items].length > -1, "array length is non-negative");
  assert(-1 < `${value}`.length, "string length is non-negative");
  assert("".length >= 0, "empty string length is non-negative");
}

export function unknownLength(value) {
  const size = value.length;
  assert(size >= 0, "an external length must be non-negative");
  assert(value.length >= 0, "this object may have a negative length");
  return size;
}

export function requireItems(value) {
  const items = [];
  assert(items.length > 0, "at least one item is required");
  assert([value].length > 0, "strictly positive is not a non-negativity check");
}

export function maybeChanged(value) {
  let items = [value];
  items = value;
  assert(items.length >= 0, "the replacement must have a non-negative length");
}
