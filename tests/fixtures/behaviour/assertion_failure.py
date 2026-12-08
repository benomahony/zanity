class Counter:
    def __init__(self):
        self.reads = 0

    @property
    def value(self):
        self.reads += 1
        if self.reads > 1:
            raise RuntimeError("unexpected second read")
        return 0


def validate(counter):
    assert counter.value > 0


if __name__ == "__main__":
    counter = Counter()
    try:
        validate(counter)
    except AssertionError:
        assert counter.reads == 1, "read exactly once"
    else:
        raise RuntimeError("expected validation to fail")
