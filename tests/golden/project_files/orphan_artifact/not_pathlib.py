from pathlib import Path


def Path(name):
    return factory(name)


Path("assets/not-pathlib.svg").write_text("<svg/>")
