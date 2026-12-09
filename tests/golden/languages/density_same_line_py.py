def on_one_line(x):
    assert x != 0
    a = 1; assert a == 1; b = 2; assert b == 2

def on_two_lines(x):
    assert x != 0
    a = 1; assert a == 1
    b = 2; assert b == 2

def twice_reported(x):
    assert x != 0
    value = 1
    assert value is not None
    assert isinstance(value, int)
