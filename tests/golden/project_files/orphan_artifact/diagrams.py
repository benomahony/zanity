from pathlib import Path


def write(name, body):
    Path(name).write_text(body)


def generate():
    Path("part1/images/direct.svg").write_text("<svg/>")
    write("part1/images/vertical-slice.svg", "<svg/>")
    write("part1/images/linked.svg", "<svg/>")
    write("part1/images/code.svg", "<svg/>")
    write(f"part1/images/{suffix}.svg", "<svg/>")
    write("../outside-project.svg", "<svg/>")
    write("part1/images/intentionally-external.svg", "<svg/>")  # zanity: ignore[orphan-artifact]


generate()
