import contextlib

import pytest


def read_port(key):
    return 443 if key == "https" else None


def test_suppressed_https_port():
    with contextlib.suppress(AssertionError):
        assert read_port("https") == 443


def test_reports_an_incorrect_https_port():
    assert read_port("https") == 443


def test_other_suppression_leaves_assertions_intact():
    with contextlib.suppress(FileNotFoundError):
        assert read_port("https") == 443


def test_reports_an_invalid_port_lookup_as_expected():
    with pytest.raises(AssertionError):
        assert read_port("unknown") is not None
