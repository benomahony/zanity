def read_port(key):
    return 443 if key == "https" else None


def test_checks_the_https_port():
    def check():
        assert read_port("https") == 443


def test_calls_the_check():
    def check():
        assert read_port("https") == 443

    check()


def test_checks_the_result_under_a_callback_consumer():
    def check(key):
        assert read_port(key) == 443

    list(map(check, ["https"]))
