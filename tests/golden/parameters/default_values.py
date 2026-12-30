GOOD = 3


def annotated(name: str, usage: int = GOOD) -> str:
    text = f"{name} {usage}"
    return text.strip()


def plain(name, usage=GOOD):
    text = f"{name} {usage}"
    return text.strip()


def unused_with_a_default(name, usage=GOOD):
    text = f"{name}"
    return text.strip()
