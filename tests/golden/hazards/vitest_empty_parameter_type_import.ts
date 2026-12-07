import type { test } from "vitest";
import { type it } from "vitest";

test("no runtime binding", () => 1);
test.each([])("only an erased binding", () => 1);
it("also no runtime binding", () => 1);
it.each([])("inline type specifier", () => 1);
