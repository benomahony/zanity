import assert from "node:assert";

export function onOneLine(x) {
    assert(x !== 0);
    const a = 1; assert(a === 1); const b = 2; assert(b === 2);
}
export function onTwoLines(x) {
    assert(x !== 0);
    const a = 1; assert(a === 1);
    const b = 2; assert(b === 2);
}
