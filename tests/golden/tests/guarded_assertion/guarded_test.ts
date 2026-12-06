import assert from "node:assert/strict";

test("ChecksReadyOnlyWhenTrue", () => {
    const result = ready();
    if (result) {
        assert.equal(result, true);
    }
});

test("ChecksReadyUnconditionally", () => {
    const result = ready();
    assert.equal(result, true);
});

test("ChecksBothPaths", () => {
    const result = ready();
    if (result) {
        assert.equal(result, true);
    } else {
        assert.equal(result, false);
    }
});

test("ChecksAfterBranch", () => {
    const result = ready();
    if (result) {
        assert.equal(result, true);
    }
    assert.equal(result, true);
});

test("ChecksDifferentGuard", () => {
    const result = ready();
    if (enabled) {
        assert.equal(result, true);
    }
});

test("ChecksDifferentValue", () => {
    const result = ready();
    if (result) {
        assert.equal(other, true);
    }
});
