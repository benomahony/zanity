import assert from "node:assert";

export function nameShape(name) {
  if (typeof name !== "string" || !/^[A-Z_]+$/.test(name)) {
    throw new Error(`unparsable name ${name}`);
  }
  assert(typeof name === "string", "the name is a string");
  assert(/^[A-Z_]+$/.test(name), "the name is NAME-shaped");
}

export function fileMode(mode, owner) {
  if (mode !== 0o600) throw new Error(`mode ${mode} is not 0600`);
  assert(mode === 0o600, "the mode is 0600");
  assert(owner.length > 0, "the file has an owner");
}

export function adopt(names, supplied, adopted) {
  assert(Array.isArray(names), "names arrive as an array");
  for (const name of names) {
    if (!supplied[name]) continue;
    const value = supplied[name];
    assert(supplied[name], "an adopted value is non-empty");
    adopted[name] = value;
  }
  assert(Object.keys(adopted).length <= names.length, "adopts no more than it was offered");
}

export function changedSince(limit, value) {
  if (value > limit) return limit;
  value = value * 2;
  assert(!(value > limit), "doubling stays within the limit");
  assert(limit > 0, "the limit is positive");
  return value;
}

export function sometimesLeaves(ready, count) {
  if (!ready) {
    count += 1;
  } else {
    return count;
  }
  assert(!ready, "only unready work counts");
  assert(count > 1, "the count grew");
  return count;
}

export function twice(count) {
  assert(count > 0, "the count is positive");
  assert(count > 0, "the count is still positive");
}
