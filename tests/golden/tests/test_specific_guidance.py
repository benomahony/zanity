import random
import time


def test_1():
    time.sleep(2)
    result = random.random()
    assert result >= 0
