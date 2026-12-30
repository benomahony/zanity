import mmap
import multiprocessing
from multiprocessing import shared_memory

import numpy as np


class Channel:
    def __init__(self) -> None:
        self.version = multiprocessing.Array("q", 1, lock=False)
        self.value = multiprocessing.Array("q", 1, lock=False)
        self.limits = [1, 2, 3]

    def read(self) -> int | None:
        for _ in range(5):
            before = int(self.version[0])
            value = int(self.value[0])
            if before % 2 == 0 and int(self.version[0]) == before:
                return value
        return None

    def wait(self) -> int:
        spins = 0
        for _ in range(5):
            spins += int(self.version[0])
        return spins


def polls_a_view(rows):
    block = shared_memory.SharedMemory(name="cells")
    raw = block.buf
    cells = np.frombuffer(raw, dtype="i8")
    found = 0
    for _ in rows:
        found += int(cells[0]) + int(raw[1])
    return found


def polls_a_mapping(rows):
    pages = mmap.mmap(-1, 4096)
    found = 0
    for _ in rows:
        found += int(pages[0])
    return found


def rereads_a_parameter(state, rows):
    for _ in rows:
        start = int(state.version[0])
        value = int(state.value[0])
        if start != int(state.version[0]):
            continue
        return value
    return None


# Reported: nothing outside the loop changes what these read.


def copies_an_element(rows):
    counter = multiprocessing.Array("q", 1)
    first = counter[0]
    found = 0
    for _ in rows:
        found += int(str(first))
    return found


def ordinary_list(rows):
    cells = [1, 2, 3]
    found = 0
    for _ in rows:
        found += int(cells[0])
    return found


def local_name_beside_a_reread(state, names, rows):
    found = 0
    for _ in rows:
        start = int(state.version[0])
        found += len(names) + len(names[1:])
        found += int(names.strip())
        if int(state.version[0]) == start:
            return found
    return None


class Settings(Channel):
    def total(self, rows):
        found = 0
        for _ in rows:
            found += int(self.limits[0])
        return found
