import contextlib


def reported():
    with (
        contextlib.suppress(ValueError),
        contextlib.suppress(KeyError),
    ):
        pass


def single_line_still_reported():
    with contextlib.suppress(ValueError):
        pass


def explained_is_left_alone():
    with (
        contextlib.suppress(ValueError),
        contextlib.suppress(KeyError),
    ):
        # Entering the managers is the whole check.
        pass
