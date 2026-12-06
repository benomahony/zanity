def load_receipt(read_receipt):
    try:
        return read_receipt()
    except OSError:
        pass
