import assert from "node:assert";

export function named(label, limit) {
  assert(label !== null, "the label is set");
  assert(typeof label === "string", "the label is text");
  assert(label.length < limit, "the label fits");
  assert(limit > 0, "the limit is positive");
}

export function owned(owner, limit) {
  assert(owner !== undefined, new TypeError("the owner is set"));
  assert(owner instanceof Map, "the owner is a map");
  assert(owner.size < limit, "the owner fits");
  assert(limit > 0, "the limit is positive");
}

export function shaped(options, limit) {
  assert(options !== null, "options are set, since typeof null is object");
  assert(typeof options === "object", "options are an object");
  assert(Object.keys(options).length < limit, "options fit");
}
