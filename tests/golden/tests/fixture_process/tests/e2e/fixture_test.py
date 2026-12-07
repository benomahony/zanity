def test_runs_fixture_process():
    subprocess.run(["./fixtures/helper"])
    subprocess.run(["ls"])
    subprocess.run(["./fixtures/helper"], shell=True)
    subprocess.run(["./fixtures/../helper"])
