"""Generate a report from reviewed public rule evidence; no network access."""
from pathlib import Path
import argparse
import json
import re

WILD = Path(__file__).resolve().parent / "wild"


def permalink(repo, revision, path, line):
    """Link to a reviewed line, not a moving branch or search result."""
    assert re.fullmatch(r"[\w.-]+/[\w.-]+", repo), repo
    assert re.fullmatch(r"[a-f0-9]{40}", revision) and line > 0, (revision, line)
    assert path and not path.startswith("/") and ".." not in Path(path).parts, path
    return f"https://github.com/{repo}/blob/{revision}/{path}#L{line}"


def rule_evidence(name):
    """Load one variant and reject repeated public occurrences."""
    assert "/" not in name and name.endswith(".json"), name
    path = WILD / name
    assert path.resolve().parent == WILD, name
    entry = json.loads(path.read_text())
    assert path.stem == f"{entry['rule']}.{entry['variant']}", path
    assert entry["scope"] and (entry["searches"] or entry.get("detector_scans") or entry.get("github_audits")), path
    findings = {}
    for finding in entry["findings"]:
        link = permalink(finding["repo"], finding["sha"], finding["path"], finding["line"])
        assert link not in findings and finding["reason"], finding
        replay = [f"[{key.title()}]({finding[key]})" for key in ("golden", "control") if finding.get(key)]
        findings[link] = finding["reason"] + (" " + " · ".join(replay) if replay else "")
    return entry, findings


def render_rule_evidence(entry, findings):
    """Report exact, confirmed occurrences separately from searches and their limits."""
    assert entry["rule"] and entry["variant"], entry
    assert entry["scope"].strip(), entry["rule"]
    print(f"## {entry['rule']} / {entry['variant']}\n")
    print(entry["scope"] + "\n")
    print(f"Confirmed occurrences: **{len(findings)}**\n")
    for link, reason in findings.items():
        print(f"- [Source]({link}): {reason}")
    for audit in entry.get("github_audits", []):
        print(f"- {audit['date']} · GitHub {audit['kind']} search: `{audit['query']}`")
        print(f"  Reviewed {audit['reviewed']} candidate(s). {audit['notes']}")
    for search in entry["searches"]:
        snapshots = search["snapshots"]
        assert snapshots, search
        print(f"\n### {search['date']} · {search['method']}\n")
        print("| Pinned repository | Test files | Parsed test functions | Parse errors | Candidate matches |")
        print("| --- | ---: | ---: | ---: | ---: |")
        for row in snapshots:
            assert re.fullmatch(r"[a-f0-9]{40}", row["sha"]), row
            repo = row["repo"]
            numbers = (row["test_files"], row["tests"], row["parse_errors"], row["exact_matches"])
            assert all(isinstance(number, int) and number >= 0 for number in numbers), row
            url = f"https://github.com/{repo}/tree/{row['sha']}"
            print(f"| [{repo}]({url}) | {numbers[0]} | {numbers[1]} | {numbers[2]} | {numbers[3]} |")


def render_detector_scans(entry):
    """Show native detector runs separately from structural search counts."""
    assert entry["rule"] and entry["variant"], entry
    assert entry["scope"].strip(), entry["rule"]
    for scan in entry.get("detector_scans", []):
        print(f"\n### {scan['date']} · Native detector scan\n")
        print(f"Command: `{scan['command']}`\n")
        if scope := scan.get("scope"):
            print(scope + "\n")
        print("| Repository | Pinned commit | Checked files | Detector hits |")
        print("| --- | --- | ---: | ---: |")
        for row in scan["snapshots"]:
            assert re.fullmatch(r"[a-f0-9]{40}", row["sha"]), row
            assert 0 <= row["detector_hits"] and 0 < row["checked_files"], row
            print(f"| {row['repo']} | `{row['sha']}` | {row['checked_files']} | {row['detector_hits']} |")


def main():
    """Render the catalogue, or validate it without producing a report."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    options = parser.parse_args()
    assert WILD.is_dir(), WILD
    entries = sorted(WILD.glob("*.json"))
    assert entries, "Add evidence in a rule.variant.json file"
    for path in entries:
        entry, findings = rule_evidence(path.name)
        if not options.check:
            render_rule_evidence(entry, findings)
            render_detector_scans(entry)


if __name__ == "__main__":
    main()
