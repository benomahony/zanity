# A bare `yield` that can never run is how Python marks a function as a generator, so a function
# whose body only raises or returns can still be iterated. It is not dead code.


async def fails_while_streaming():
    raise RuntimeError("stream failed")
    yield


def returns_nothing_but_iterates():
    return
    yield


def generator_that_never_yields(items):
    if False:
        yield
    return items


# Not the idiom: each of these is reported.


def real_dead_statement():
    raise RuntimeError("done")
    print("never printed")


def dead_yield_with_a_value():
    yield 1
    return
    yield 2


def dead_yield_from():
    raise RuntimeError("done")
    yield from range(3)


def real_constant_condition():
    if False:
        print("never printed")
