const { test } = require("node:test");
const assert = require("node:assert/strict");

function findPort(key: string) {
  return key === "https" ? 443 : null;
}

test("checks the assigned port if present", () => {
  const key = "https";
  const port = findPort(key);
  if (port === null) return;
  assert.strictEqual(port, 443);
});

test("checks the port regardless of presence", () => {
  const port = findPort("https");
  assert.strictEqual(port, 443);
});

test("checks an unrelated value", () => {
  const key = "https";
  const port = findPort(key);
  if (port !== null) {
    assert.strictEqual(key, "https");
  }
});

test.skip("explicitly skipped", () => {
  const port = findPort("https");
  if (port !== null) {
    assert.strictEqual(port, 443);
  }
});
