def loses_handle(path: str) -> None:
    open(path)


def managed(path: str) -> None:
    with open(path) as stream:
        stream.read()


def close_in_finally(path: str) -> None:
    stream = open(path)
    try:
        stream.read()
    finally:
        stream.close()


def transfer(path: str):
    return open(path)


def borrowed_descriptor(fd: int) -> None:
    open(fd, closefd=False)
