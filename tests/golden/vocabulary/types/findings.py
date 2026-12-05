class Finding:
    pass


class Store:
    rows = 0


def sort_findings(found):
    return [Finding() for _ in found]


def count_findings(found):
    return len(found) + Store().rows


def drop_finding():
    return None
