import { openSync } from "node:fs";
import { openSync as custom } from "../local-file";
import type { openSync as typeOnly } from "node:fs";
import { type openSync as inlineType } from "node:fs";

function losesNoStandardHandle(openSync: (s: string) => unknown) {
  openSync("local");
  custom("local");
  typeOnly("local");
  inlineType("local");
}
