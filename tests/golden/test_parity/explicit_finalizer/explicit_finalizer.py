def release(handle):
    handle.__del__()


def close(handle):
    handle.close()
