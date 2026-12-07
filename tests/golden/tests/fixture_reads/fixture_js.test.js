test("reads repo fixtures", () => {
    fs.readFileSync("fixtures/case.json");
    fs.promises.readFile("testdata/case.json");
    fs.readFileSync("settings.toml");
    fs.writeFileSync("fixtures/case.json", content);
    fs.readFileSync("fixtures/case.json", {flag: "w"});
});
