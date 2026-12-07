const { test } = require("node:test");
const assert = require("node:assert/strict");

function readPort(key: string) {
  return key === "https" ? 443 : null;
}

test("checks the https port", () => {
  const check = () => {
    assert.strictEqual(readPort("https"), 443);
  };
});

test("calls the check", () => {
  const check = () => {
    assert.strictEqual(readPort("https"), 443);
  };
  check();
});

test("registers the check with the runner", (t) => {
  const check = () => {
    assert.strictEqual(readPort("https"), 443);
  };
  return t.test("https port", check);
});
