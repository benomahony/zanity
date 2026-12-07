def empty():
    try:
        return load()
    except OSError:
        return []  # expect empty

def fabricated():
    try:
        return load()
    except OSError:
        return {"items": [2]}  # expect fabricated

def visible_degradation():
    try:
        return load()
    except OSError:
        return {"degraded": True, "items": []}

def mixed(cached):
    try:
        return load()
    except OSError:
        return [cached, 2]

def legitimate():
    return []
