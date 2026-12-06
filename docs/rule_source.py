"""Read the documentation fields directly from the built-in Rule definitions."""

import json
import re
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


RULE_FIELD = re.compile(r'\.(\w+) = (?:"((?:[^"\\]|\\.)*)"|\.@?"?(\w+)"?|&\.\{([^}]*)\}|(true))')


def zig_rules(source: str = "src/rules.zig") -> list[dict[str, str]]:
    """Read each named check's detection description, advice, severity and activation tier from its Zig declaration."""
    lines = (REPO / source).read_text().splitlines()
    rules = []
    for number, line in enumerate(lines, 1):
        if not line.startswith('    .{ .name = "'):
            continue
        fields = {"source": source, "line": str(number)}
        for name, text, tag, items, flag in RULE_FIELD.findall(line):
            fields.setdefault(name, json.loads('"' + text + '"') or tag or items.replace('"', "") or flag)
        rules.append(fields)
    assert rules, f"found no rules in {source}; is each still written on one line as .{{ .name = ... }}?"
    unparsed = [r["name"] for r in rules if not all(r.get(field) for field in ("description", "severity", "tier", "advice"))]
    assert not unparsed, f"missing description, severity, tier or advice for {unparsed[:3]} in {source}; add the field to its Rule definition"
    return rules


def tiers() -> dict[str, str]:
    """When a rule in each tier runs, as rule.zig's tier_descriptions says it."""
    text = (REPO / "src" / "rule.zig").read_text()
    block = text[text.index("pub const tier_descriptions") :].partition("});")[0]
    found = dict(re.findall(r'\.(\w+) = "([^"]+)"', block))
    assert found, "found no tier_descriptions in src/rule.zig; check the pattern in tiers()"
    assert "default" in found, f"tier_descriptions in src/rule.zig has {list(found)} but no default; check the pattern in tiers()"
    return found
