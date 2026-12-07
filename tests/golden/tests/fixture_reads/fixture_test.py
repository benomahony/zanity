def test_reads_repo_fixture():
    open("fixtures/case.json")
    open('testdata/case.json', "rb")
    open("settings.toml")
    open("fixtures/case.json", "w")
    open("fixtures/case.json", "r", opener=custom_open)
    open("fixtures/../settings.toml")
