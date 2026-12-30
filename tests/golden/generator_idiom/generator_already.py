# A bare `yield` that never runs is dead code when the function yields elsewhere, and what
# follows one never runs either.


def yields_before_the_return(items):
    yield items
    return
    yield


def yields_under_a_constant(items):
    yield items
    if False:
        yield


def second_marker(ready):
    if ready:
        return
        yield
    raise RuntimeError("not ready")
    yield


def hides_what_follows():
    raise RuntimeError("done")
    yield
    print("never printed")


# Not reported: the yield above it belongs to the function inside, not to this one.


def holds_another_generator():
    def inner():
        yield 1

    return inner
    yield
