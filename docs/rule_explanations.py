"""Read what goes wrong, how correct code satisfies each rule, and its examples from src/explanations.md."""

import re

from rule_source import REPO

FENCE = re.compile(r"^```(\S+)\n(.*?)^```$", re.M | re.S)


def rule_explanations() -> dict[str, dict[str, str]]:
    """For each named check: the harm it prevents, how correct code satisfies it, and its example before and after."""
    sections = re.split(r"^## ", (REPO / "src/explanations.md").read_text(), flags=re.M)[1:]
    found = {}
    for section in sections:
        name, _, body = section.partition("\n")
        text, _, files = body.partition("\nReported:\n")
        consequence, _, already_right = text.partition("\nRight: ")
        reported, _, fixed = files.partition("\nFixed:\n")
        assert consequence.strip() and already_right.strip(), f"{name} in src/explanations.md needs what goes wrong and a 'Right: ' paragraph"
        found[name] = {"consequence": consequence.strip(), "already_right": already_right.strip(), "reported": reported, "fixed": fixed}
    assert len(found) == len(sections), "src/explanations.md explains a rule twice; keep one section for each"
    return found


def example_files(text: str) -> list[tuple[str, str]]:
    """The path and code of each file in one version of an example."""
    files = FENCE.findall(text)
    assert len(files) * 2 == len(re.findall(r"^```", text, re.M)), f"an example in src/explanations.md has a fence without a path or an end: {text[:80]!r}"
    assert all(code.strip() for _, code in files), f"an example in src/explanations.md has an empty file: {text[:80]!r}"
    return files
