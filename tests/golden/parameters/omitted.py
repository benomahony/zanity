def omitted(items: list[int], seed: int = 1) -> int:
    total = sum(items)
    return total * 2


def sometimes(items, seed=1):
    total = sum(items)
    return total * 2


def always(items, seed):
    total = sum(items)
    return total * 2


def spread(items, seed=1):
    total = sum(items)
    return total * 2


def by_name_only(*items, seed=1):
    total = sum(items)
    return total * 2


class Solver:
    def solve(self, items, seed=1):
        total = sum(items)
        return total * 2

    def run(self):
        return self.solve([1]) + self.solve([1], 2) + self.solve([2], 3)


def used(items, seed=1):
    total = sum(items)
    return total * seed


print(omitted([1, 2]), omitted(items=[1, 2]))
print(sometimes([1, 2]), sometimes([1], 3), sometimes([1], seed=max(1, 2)))
print(always([1, 2], 3), always(seed=3, items=[1, 2]))
print(spread(*[[1], 2]))
print(by_name_only(1, 2, 3), by_name_only(1, seed=2))
print(used([1, 2]))
