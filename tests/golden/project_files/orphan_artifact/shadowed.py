from pathlib import Path


def write(name, body):
    Path(name).write_text(body)


write = send_elsewhere
write("assets/not-a-proven-write.svg", "<svg/>")
