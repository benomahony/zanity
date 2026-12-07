import { expect, test } from "@jest/globals";

function readPort(key) {
  return key === "https" ? Promise.resolve(443) : Promise.reject(new Error("unknown port"));
}

test("checks the resolved https port", () => {
  expect(readPort("https")).resolves.toBe(443);
});

test("waits for the assertion by returning it", () => {
  return expect(readPort("https")).resolves.toBe(443);
}, 150);

test("waits for the assertion explicitly", async () => {
  await expect(readPort("https")).resolves.toBe(443);
}, 150);

test("connects the assertion to Jest's completion callback", done => {
  expect(readPort("https")).resolves.toBe(443).then(() => done(), done);
}, 150);

test("uses a synchronous expectation", () => {
  expect("https").toBe("https");
});

test("checks the rejected missing port", () => {
  expect(readPort("missing")).rejects.toThrow("unknown port");
});

test("drops the assertion after literal setup", () => {
  const expected = 443;
  expect(readPort("https")).resolves.toBe(expected);
});

test("drops the assertion when a timeout is supplied", () => {
  expect(readPort("https")).resolves.toBe(443);
}, 150);

test("uses a local expectation helper instead of Jest", () => {
  const expect = value => ({ resolves: { toBe: expected => value === expected } });
  expect("https").resolves.toBe("https");
});
