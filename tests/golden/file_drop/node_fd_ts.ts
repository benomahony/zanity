import { openSync as acquire, closeSync } from "node:fs";

function losesHandle(path: string): void {
  acquire(path, "r");
}

function closesHandle(path: string): void {
  const fd = acquire(path, "r");
  closeSync(fd);
}

import * as fs from "node:fs";
fs.openSync("example", "r");
