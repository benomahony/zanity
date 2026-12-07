"""Find public GitHub candidates for a rule, independently of Bench."""
import argparse
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from docs.rule_source import REPO, zig_rules
from evidence.wild_report import WILD, rule_evidence

REGISTRIES = ("src/rules.zig", "src/catalogue_questions.zig")
QUERIES = Path(__file__).with_name("github_queries.json")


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


def public_candidates(recipe, limit, token):
    """Fetch one bounded page, and never list private or fork results as evidence."""
    kind, query = recipe["kind"], recipe["query"]
    assert kind in ("code", "commits"), kind
    assert query.strip() and 1 <= limit <= 100, (query, limit)
    url = "https://api.github.com/search/" + kind + "?" + urlencode({"q": query + " is:public", "per_page": limit})
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "zanity-wild-evidence"}
    if token:
        headers["Authorization"] = "Bearer " + token
    with urlopen(Request(url, headers=headers), timeout=30) as response:
        page = json.load(response)
    items = page["items"]
    links = sorted({
        item["html_url"] for item in items
        if item["repository"]["private"] is False and not item["repository"].get("fork", False)
    })
    assert len(items) <= limit, len(items)
    return {
        "kind": kind, "query": query + " is:public",
        "github_total": page["total_count"], "incomplete": page["incomplete_results"],
        "returned": len(items), "public_candidate_urls": links,
    }


def reviewed_rule_records():
    """Index reviewed search records; a replay or a recipe alone does not count."""
    assert WILD.is_dir(), WILD
    reviewed = {}
    for path in sorted(WILD.glob("*.json")):
        entry, findings = rule_evidence(path.name)
        audits = entry.get("github_audits", [])
        if not audits:
            continue
        assert all(item["query"].strip() and item["reviewed"] > 0 for item in audits), path
        assert entry["rule"], path
        state = reviewed.setdefault(entry["rule"], {"audited": True, "confirmed": False, "golden": False})
        state["confirmed"] |= bool(findings)
        goldens = [item["golden"] for item in entry["findings"] if item.get("golden")]
        for golden in goldens:
            file = (REPO / golden).resolve()
            assert file.is_relative_to(REPO / "tests" / "golden") and file.suffix == ".expected", golden
            assert f"[{entry['rule']}]" in file.read_text(), golden
            assert (file.with_suffix("").is_dir() or any(p != file for p in file.parent.glob(file.stem + ".*"))), golden
        state["golden"] |= bool(goldens)
    return reviewed



def search_selected_rules(selected, recipes, states, args):
    """Run only requested rule searches and require review evidence for new rule IDs."""
    assert args.base or len(selected) == 1, selected
    assert 1 <= args.limit <= 100, args.limit
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    errors = []
    for name in sorted(selected):
        if name not in recipes:
            errors.append(f"{name}: add a public code or commit search recipe")
            continue
        for recipe in recipes[name]:
            try:
                print(json.dumps({"rule": name, **public_candidates(recipe, args.limit, token)}), flush=True)
            except HTTPError as exc:
                errors.append(f"{name}: GitHub {recipe['kind']} search returned HTTP {exc.code}; this is not a zero-result search")
                break
        if args.base and not states.get(name, {}).get("golden"):
            errors.append(f"{name}: record a reviewed public match and its golden before landing")
    if errors:
        raise SystemExit("\n".join(errors))
def main():
    """Search candidates, or inventory the existing rules awaiting backfill."""
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--rule", help="Look up candidates for one rule")
    mode.add_argument("--base", help="Search and check evidence for rules added since this commit")
    mode.add_argument("--backfill", action="store_true", help="List every existing rule and its evidence status")
    parser.add_argument("--limit", type=int, choices=range(1, 101), default=20, metavar="1..100")
    args = parser.parse_args()
    recipes = json.loads(QUERIES.read_text())
    states = reviewed_rule_records()
    known = registered_check_ids(REGISTRIES)
    if args.backfill:
        for name in sorted(known):
            state = states.get(name, {})
            status = ("public golden" if state.get("golden") else "confirmed, golden pending" if state.get("confirmed")
                      else "searched, none confirmed" if state.get("audited") else "not searched")
            print(f"{name}\t{status}")
        return
    selected = rules_added_since(args.base) if args.base else {args.rule}
    assert known and recipes, "Search needs both the rule registry and discovery recipes"
    assert selected <= known, f"Unknown rule(s): {', '.join(sorted(selected - known))}"
    search_selected_rules(selected, recipes, states, args)



if __name__ == "__main__":
    main()
