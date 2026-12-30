// Command lines a shell parses, built at runtime or fixed.
import { spawn, execFile } from "node:child_process";
import * as child_process from "node:child_process";

export function reported(folder, commands, container, done) {
  spawn(`tar -cf backup.tar ${folder}`, { shell: true });
  spawn("tar -cf backup.tar " + folder, { stdio: "inherit", shell: true });
  spawn(commands.pack, [], { shell: "/bin/bash" });
  child_process.spawnSync(folder, { "shell": true });
  child_process.execFileSync(commands["pack"], [], { shell: true });
  execFile(commands.find(folder), [], { shell: true }, done);
  spawn("tar", ["-cf", "backup.tar", folder], { shell: true });
  spawn("tar", commands, { shell: true });
  spawn("tar", ["-cf", ...commands], { shell: true });
  spawn("sh", ["-c", `tar -cf backup.tar ${folder}`]);
  child_process.execFileSync("/bin/bash", ["-lc", folder]);
  spawn("docker", ["exec", container, "sh", "-c", "tar -cf backup.tar " + folder]);
}

export function fixed(folder, container) {
  spawn("tar -cf backup.tar data", { shell: true });
  spawn(`tar -cf backup.tar data`, { shell: true });
  spawn("tar", ["-cf", "backup.tar", "data"], { shell: true });
  spawn("tar", ["-cf", "backup.tar", folder]);
  spawn("tar", ["-cf", "backup.tar", folder], { shell: false });
  spawn(folder, [], { stdio: "inherit" });
  spawn("sh", ["-c", "tar -cf backup.tar data"]);
  spawn("sh", ["-c", 'tar -cf backup.tar "$1"', "sh", folder]);
  spawn("docker", ["exec", container, "sh", "-c", "ls"]);
  spawn("grep", ["-c", folder]);
}
