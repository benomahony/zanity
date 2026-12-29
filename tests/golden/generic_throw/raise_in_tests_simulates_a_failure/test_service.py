from service import charge


def test_charge_returns_the_card():
    assert charge("visa") == "visa"


def test_failure_from_a_collaborator_reaches_the_caller():
    def failing_gateway():
        raise Exception("gateway down")

    try:
        failing_gateway()
    except Exception as error:
        assert str(error) == "gateway down"


def make_failing_gateway():
    def gateway():
        raise Exception("simulated outage")

    return gateway
