def f(x):
    while True:
        assert x is not None, "input must be supplied"
        assert isinstance(x, int), f"input must be a whole number, got {x!r}"

def g(y):
    return y


f(g(1))
