import { expect, test } from "vitest";

test("the framework handles its own asynchronous checks", () => {
  expect(Promise.resolve(443)).resolves.toBe(443);
});
