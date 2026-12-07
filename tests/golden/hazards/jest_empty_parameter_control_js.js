import { test, expect } from "@jest/globals";

test("active", () => expect(1).toBe(1));
test.each([])("Jest rejects this table", (value) => expect(value).toBe(1));
