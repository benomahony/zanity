import { it, expect } from "vitest";

it.each([])("empty before an active test", (value: number) => expect(value).toBe(1));
it("active", () => expect(1).toBe(1));
it.each([])("empty after an active test", (value: number) => expect(value).toBe(1));
it.skip.each([])("intentionally skipped", (value: number) => expect(value).toBe(1));
it.each([[1]])("one case", (value: number) => expect(value).toBe(1));

function shadowed(it: (name: string, run: () => void) => void) {
  it("unrelated active binding", () => expect(1).toBe(1));
}
