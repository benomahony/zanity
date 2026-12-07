import { spawnSync as start } from "node:child_process";

function ignores() {
    start("fixed-tool");
}
function checks() {
    const result = start("fixed-tool");
    if (result.error || result.status !== 0) {
        throw result.error ?? new Error("fixed tool failed");
    }
}
function propagates() {
    return start("fixed-tool");
}
