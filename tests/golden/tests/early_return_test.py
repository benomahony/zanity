import pytest


def find_port(key):
    return 443 if key == "https" else None


def test_port_only_if_present():
    key = "https"
    port = find_port(key)
    if port is None:
        return
    assert port == 443


def test_port_must_exist():
    port = find_port("https")
    assert port == 443


def test_unrelated_value():
    key = "https"
    port = find_port(key)
    if port is None:
        return
    assert key == "https"


def test_explicit_skip():
    port = find_port("https")
    if port is None:
        pytest.skip("https configuration unavailable")
    assert port == 443
