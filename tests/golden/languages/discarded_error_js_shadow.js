import { spawnSync } from "node:child_process";

function runWrapper(spawnSync) {
  spawnSync("fixed-tool");
}
