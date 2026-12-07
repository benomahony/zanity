test("runs fixture processes", () => {
    child_process.execFile("./fixtures/helper");
    child_process.execFile("ls");
    child_process.execFile("./fixtures/helper", {cwd: outside});
    child_process.exec("./fixtures/helper");
});
