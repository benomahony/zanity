def test_checks_total_if_truthy():
    result = total()
    if result:
        assert result == 100


def test_checks_total_unconditionally():
    result = total()
    assert result == 100


def test_checks_total_on_both_paths():
    result = total()
    if result:
        assert result == 100
    else:
        assert result == 0


def test_checks_total_after_branch():
    result = total()
    if result:
        assert result == 100
    assert result is not None


def test_uses_unrelated_guard():
    result = total()
    if expensive_checks_enabled:
        assert result == 100


def test_checks_something_else():
    result = total()
    if result:
        assert other_total == 100


def check_total_if_truthy():
    result = total()
    if result:
        assert result == 100
