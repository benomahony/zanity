def loses():
    try:
        load()
    except OSError:
        raise RuntimeError("loading failed") from None

def explicit():
    try:
        load()
    except OSError as original:
        raise RuntimeError("loading failed") from original

def implicit():
    try:
        load()
    except OSError:
        raise RuntimeError("loading failed")

def reraises():
    try:
        load()
    except OSError:
        raise
