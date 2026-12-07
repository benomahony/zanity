seen = {}
snapshot = {"one": 1}
immutable = (1, 2)
__all__ = []
queue = list()
shadowed = []
global_only = []

def remember(key, value):
    seen[key] = value

def discard(key):
    seen.pop(key, None)

def reset():
    global queue
    queue = []

def append_to_queue(value):
    queue.append(value)

def local(shadowed):
    shadowed.append(1)
    __all__.append("local")
    return snapshot["one"], immutable

def declaration_only():
    global global_only

def shadow_after():
    shadowed = []
    shadowed.append(1)

def closure():
    shadowed = []

    def inner():
        shadowed.append(1)

    return inner

class UsesGlobal:
    seen = []

    def save(self, key, value):
        seen[key] = value
