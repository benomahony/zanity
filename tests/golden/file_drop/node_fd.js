import { openSync, closeSync, fstatSync } from "node:fs";

openSync(path, "r");

export function read(path) {
  const owned = openSync(path, "r");
  try {
    return fstatSync(owned);
  } finally {
    closeSync(owned);
  }
}

export function transfer(path) {
  return openSync(path, "r");
}

import * as disk from "node:fs";
disk.openSync(path, "r");
