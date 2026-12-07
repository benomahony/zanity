import { test, it, expect } from "vitest";

test.each([])("empty before an active test", (value) => expect(value).toBe(1));
const expected = 1;
it("active", () => expect(expected).toBe(1));
test.each([ ])("empty after an active test", (value) => expect(value).toBe(1));
test.skip.each([])("intentionally skipped", (value) => expect(value).toBe(1));
test.each([[1]])("one case", (value) => expect(value).toBe(1));

function shadowed(test) {
  test("unrelated active binding", () => expect(1).toBe(1));
  test.each([])("unrelated binding", (value) => expect(value).toBe(1));
}

const rows = [];
test.each(rows)("could be populated elsewhere", (value) => expect(value).toBe(1));
