def changing_list(values):
    value = [next(values)]
    assert value == [next(values)]

def empty_dict():
    value = {}
    assert value == {}

def different_text():
    value = "not equal"
    assert value == "notequal"

def same_text():
    value = "same text"
    assert value == "same text"
