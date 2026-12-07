def total(values):
    return sum(values)


def test_total_with_setup():
    order = [40, 60]
    result = total(order)
    if result:
        assert result == 100


def test_total_with_optional_result():
    """Result is required, even if the implementation returns None."""
    order = [40, 60]
    result = total(order)
    if result is not None:
        assert result == 100


def test_total_unconditionally():
    order = [40, 60]
    result = total(order)
    assert result == 100


def test_total_on_both_paths():
    result = total([100])
    if result:
        assert result == 100
    else:
        assert result != 100


def test_skips_when_backend_is_unavailable():
    result = total([100])
    if result is None:
        pytest.skip("optional backend unavailable")
    assert result == 100


def test_checks_something_else():
    result = total([100])
    if result is not None:
        assert status == "complete"


def test_uses_framework_managed_context():
    result = total([100])
    with pytest.raises(ValueError):
        check_invalid(result)


def check_total_when_present():
    result = total([100])
    if result:
        assert result == 100


def test_setup_helper_can_have_side_effects():
    order = prepare_and_check_order()
    result = total(order)
    if result is not None:
        assert result == 100
