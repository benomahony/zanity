"""Require a reviewed public occurrence and golden for each added rule ID."""
import argparse
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from docs.rule_source import REPO, zig_rules
from evidence.wild_report import WILD, rule_evidence

REGISTRIES = ("src/rules.zig", "src/catalogue_questions.zig")


def registered_check_ids(sources):
    """Read identifiers of the checks that report findings and can be selected on the command line."""
    rows = [row["name"] for source in sources for row in zig_rules(str(source))]
    assert rows, "The inventory cannot be empty"
    assert len(rows) == len(set(rows)), "Rule names must be unique"
    return set(rows)


def rules_added_since(base):
    """Compare canonical IDs, not lines changed in the registry."""
    assert base and not base.startswith("-"), base
    current = registered_check_ids(REGISTRIES)
    with TemporaryDirectory() as tmp:
        paths = []
        for source in REGISTRIES:
            path = Path(tmp) / Path(source).name
            path.write_bytes(subprocess.check_output(["git", "show", f"{base}:{source}"], cwd=REPO))
            paths.append(path)
        previous = registered_check_ids(paths)
    assert previous, "The base revision must have a readable rule registry"
    return current - previous


def rules_with_public_goldens():
    """Read checked-in evidence without doing any search or network access."""
    assert WILD.is_dir(), WILD
    covered = set()
    for path in sorted(WILD.glob("*.json")):
        entry, _ = rule_evidence(path.name)
        rule = entry["rule"]
        assert rule, path
        for finding in entry["findings"]:
            golden = finding.get("golden")
            if not golden:
                continue
            file = (REPO / golden).resolve()
            assert file.is_relative_to(REPO / "tests" / "golden") and file.suffix == ".expected", golden
            assert f"[{rule}]" in file.read_text(), golden
            assert (file.with_suffix("").is_dir() or any(p != file for p in file.parent.glob(file.stem + ".*"))), golden
            covered.add(rule)
    return covered


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", required=True, help="Base commit of the proposed change")
    args = parser.parse_args()
    added = rules_added_since(args.base)
    missing = added - rules_with_public_goldens()
    if missing:
        raise SystemExit("\n".join(f"{rule}: record a reviewed public match and its golden" for rule in sorted(missing)))
    print(f"{len(added)} new rules, all with public evidence: {', '.join(sorted(added))}" if added else "No new rules, so no evidence is needed.")
