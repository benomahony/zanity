def label_shape(label, allowed):
    if (label is None or label not in allowed):
        raise ValueError("label must be one of the allowed labels")
    assert label is not None, "label is present"
    assert label in allowed, "label is allowed"
    return label


def copy_if_ready(ready, supplied, copied):
    for name in supplied:
        if not ready:
            continue
        value = supplied[name]
        assert ready, "copying is ready"
        copied[name] = value


def agrees_twice(count):
    assert count > 0, "count is positive"
    assert count > 0, "count is still positive"


def both_hold(ready, allowed):
    assert ready and allowed, "both checks hold"
    assert (ready), "ready is set"
    assert allowed, "allowed is set"


def changed_since(ready):
    if not ready:
        return
    ready = False
    assert ready, "ready is still set"


def may_fall_through(ready, stop):
    if not ready:
        if stop:
            return
    assert ready, "ready is set"


def alternative_exists(ready, stop):
    if not ready:
        stop = True
    elif stop:
        return
    assert ready, "ready is set"


def equality_is_overloadable(value, other):
    if value != other:
        return
    assert value == other, "comparison agrees"


def chained_comparison(value, lower, upper):
    if lower is not value is not upper:
        return
    assert lower is value is upper, "they identify the same object"


def quiet_density(ready, error):
    if not ready:
        raise error
    assert ready, "ready is set"
    assert error is not None, "an error exists"


def drain_until_done(poll, finished):
    while poll():
        if finished:
            break
        assert not finished, "the drain has not finished"
