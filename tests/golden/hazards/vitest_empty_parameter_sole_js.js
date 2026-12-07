import { test, expect } from "vitest";

test.each([])("no runner suite", (value) => expect(value).toBe(1));
