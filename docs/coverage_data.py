"""Render language coverage from the same rules, omissions and findings as src/coverage.zig.

The page is static HTML; coverage.js only filters it and opens the evidence for a cell.
No counts, rule lists or omission reasons are maintained separately from their sources.
"""

import configparser
import json
import re
from collections import Counter
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SOURCE = "https://github.com/benomahony/zanity/blob/main/"
STRING = r'"(?:[^"\\]|\\.)*"'
LABELS = {"python": "Python", "typescript": "TypeScript", "javascript": "JavaScript", "go": "Go", "rust": "Rust", "java": "Java", "csharp": "C#", "swift": "Swift", "lua": "Lua", "kotlin": "Kotlin", "odin": "Odin", "blood": "Blood", "zig": "Zig"}
SHORT_LABELS = {"python": "Py", "typescript": "TS", "javascript": "JS", "csharp": "C#"}
STATES = {
    "covered": ("Tested", "✓", "Runs here, with a golden test that expects a finding."),
    "untested": ("Test gap", "?", "Runs here, but no golden test expects a finding yet."),
    "unsupported": ("Unsupported", "×", "Applies here, but the language adapter cannot check it yet."),
    "not-applicable": ("Not applicable", "—", "The language lacks the construct, or already prevents the mistake."),
}


def coverage_languages() -> list[dict]:
    """Read the manifest's entries and omission sentences, rejecting an unrecognised format."""
    text = (REPO / "languages/manifest.zon").read_text()
    blocks = list(re.finditer(r"^    \.\{\n(.*?)^    \},?$", text, re.M | re.S))
    assert blocks, "languages/manifest.zon has no entries; expected indented .{ ... }, blocks"
    assert len(blocks) == len(re.findall(r"^        \.name =", text, re.M)), "could not read every language in languages/manifest.zon"
    result = []
    for block in blocks:
        body = block[1]
        name = re.search(rf"^        \.name = ({STRING}),$", body, re.M)
        extensions = re.search(r"^        \.extensions = \.\{([^}]+)\},$", body, re.M)
        assert name and extensions, "each language in manifest.zon needs a name and file extensions"
        name = json.loads(name[1])
        omissions = {}
        for group in re.finditer(r"^        \.(unsupported|not_applicable) = \.\{\n(.*?)^        \},$", body, re.M | re.S):
            entries = re.finditer(rf"\.\{{ \.rule = ({STRING}), \.reason = ({STRING}) \}}", group[2])
            parsed = 0
            for entry in entries:
                parsed += 1
                rule, reason = json.loads(entry[1]), json.loads(entry[2])
                assert rule not in omissions and reason.endswith("."), f"{name} repeats {rule} or has no complete reason"
                line = text.count("\n", 0, block.start(1) + group.start(2) + entry.start()) + 1
                omissions[rule] = (group[1].replace("_", "-"), reason, f"{SOURCE}languages/manifest.zon#L{line}")
            assert parsed == group[2].count(".rule ="), f"read {parsed} {name} omissions from {group[2]!r}; keep each rule and reason on one line"
        result.append({"name": name, "label": LABELS.get(name, name.title()), "extensions": re.findall(STRING, extensions[1]), "omissions": omissions})
    assert len({item["name"] for item in result}) == len(result), "languages/manifest.zon repeats a language"
    return sorted(result, key=lambda item: item["label"].casefold())


def golden_findings(adapters: list[dict]) -> dict[tuple[str, str], str]:
    """One link to a golden expectation per language/rule, just as buildGoldenFindings counts."""
    extensions = {json.loads(ext): adapter["name"] for adapter in adapters for ext in adapter["extensions"]}
    assert extensions, "the language manifest lists no file extensions for golden cases"
    assert len(extensions) == sum(len(adapter["extensions"]) for adapter in adapters), "two language adapters claim the same extension"
    found = {}
    for path in sorted((REPO / "tests/golden").rglob("*.expected")):
        for number, line in enumerate(path.read_text().splitlines(), 1):
            filename, colon, _ = line.partition(":")
            name = extensions.get(Path(filename).suffix.removeprefix("."))
            opening = line.rfind(" [")
            if colon and name and opening >= 0 and line.endswith("]"):
                key = (name, line[opening + 2 : -1])
                found.setdefault(key, f"{SOURCE}{path.relative_to(REPO).as_posix()}#L{number}")
    assert found, "no golden case expects a finding; tests/golden must be present when building the docs"
    return found


def coverage(rules: list[dict]) -> tuple[list[dict], list[dict]]:
    """Classify only the rules readsLanguage() includes, and verify the committed gap ratchet."""
    tracked = sorted((rule for rule in rules if not rule.get("question") and (rule.get("needs") or rule.get("pattern"))), key=lambda rule: rule["name"])
    assert tracked, "src/rules.zig has no language-sensitive rules; check its needs, pattern and question fields"
    assert len({rule["name"] for rule in tracked}) == len(tracked), "src/rules.zig repeats a rule name"
    adapters = coverage_languages()
    findings = golden_findings(adapters)
    gaps = configparser.ConfigParser(allow_no_value=True, delimiters=("=",), interpolation=None)
    gaps.read(REPO / "tests/golden/untested.txt")
    assert set(gaps.sections()) == {adapter["name"] for adapter in adapters}, "tests/golden/untested.txt has different languages from the manifest; run zig build coverage"
    for adapter in adapters:
        cells = {}
        for rule in tracked:
            name = rule["name"]
            omitted = adapter["omissions"].get(name) or adapter["omissions"].get(rule.get("alias"))
            evidence = findings.get(
                (adapter["name"], name),
                findings.get((adapter["name"], rule.get("alias", ""))),
            )
            if omitted:
                cells[name] = omitted
            elif evidence:
                cells[name] = ("covered", STATES["covered"][2], evidence)
            else:
                cells[name] = ("untested", STATES["untested"][2], f"{SOURCE}tests/golden/untested.txt")
        missing = {name for name, cell in cells.items() if cell[0] == "untested"}
        assert missing == set(gaps[adapter["name"]]), f"{adapter['name']}'s golden findings differ from tests/golden/untested.txt; run zig build coverage, then python3 docs/sync.py"
        adapter["cells"] = cells
        adapter["counts"] = Counter(cell[0] for cell in cells.values())
    return tracked, adapters


def coverage_percent(counts: Counter) -> str:
    """Tested / applicable: unsupported rules stay in the denominator, N/A rules do not."""
    applicable = sum(counts[state] for state in ("covered", "untested", "unsupported"))
    assert applicable > 0, f"cannot compute a coverage percentage for {applicable} applicable rules"
    assert 0 <= counts["covered"] <= applicable, f"{counts['covered']} tested rules must be a subset of {applicable} applicable rules"
    return f"{100 * counts['covered'] / applicable:.1f}"
