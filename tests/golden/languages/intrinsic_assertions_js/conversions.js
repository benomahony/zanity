import assert from "node:assert/strict";

export function stringConversion(value) {
  const text = String(value);
  assert(typeof text === "string", "conversion returns a string");
  return text;
}

export function stringInterpolation(value) {
  const text = `${value}`;
  assert("string" === typeof text, "interpolation returns a string");
  return text;
}

export function inlineConversion(value) {
  assert(typeof String(value) === "string", "conversion returns a string");
}

export function requireNonempty(value) {
  const text = String(value);
  assert(text, "empty strings are not allowed");
  assert(text.length > 0, "empty strings are not allowed");
  return text;
}

export function tagResult(tag, value) {
  const result = tag`${value}`;
  assert(typeof result === "string", "this tag must return text");
  return result;
}

export function wrongType(value) {
  const text = String(value);
  assert(typeof text === "number", "the caller expects a number");
  assert(typeof String(typeof value === "string") === "number", "the outer comparison still expects a number");
}

export function setter(box, value) {
  box.text = String(value);
  assert(typeof box.text === "string", "the setter must preserve the type");
}
