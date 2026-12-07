import type { spawnSync as Spawn } from "node:child_process";
import { type spawnSync as Start } from "node:child_process";

type ProcessStarter = typeof Spawn | typeof Start;

function callsItsParameter(Spawn: ProcessStarter): void {
    Spawn("fixed-tool");
}
