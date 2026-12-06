// eslint-disable-next-line no-console
console.log("fixture");

// @ts-ignore
export const size = "small".length;

/* c8 ignore next */
export function skippedByCoverage() {
  return size;
}

// The eslint setup is described in the project guide.
export const example = "eslint-disable";
