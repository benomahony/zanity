def pytest_collection_modifyitems(items):
    items.sort(key=slowest_last)


def slowest_last(item):
    return item.name


def collect_nothing(items):
    return items[:0]


class Plugin:
    def pytest_configure(self, config):
        return config


print(Plugin())
