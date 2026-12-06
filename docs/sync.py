"""Generate the rule reference and test checks from the Rule definitions in src/.

Every built-in rule must have a description in code. Language coverage comes from those same
rules, the language manifest and golden expectations. The getting started guide follows the
README installation and usage instructions; it is not a source of rule descriptions.

Usage: python3 docs/sync.py [--check]

--check writes nothing and fails if any page differs from what its source would write, so a page
edited by hand, or a source edited without rerunning this, fails `zig build test`.
"""

import re
import sys
from pathlib import Path

import rule_coverage
import rule_reference
from learning import render_understanding
from rule_source import zig_rules, tiers

DOCS = Path(__file__).parent.resolve()
REPO = DOCS.parent
CONTENT = DOCS / "content"
PAGES = {
    "guide.smd": ("Getting started", "Install zanity, check a repository, and keep it clean in pre-commit, CI and your editor.", "page.shtml", "## Install", "## Rules"),
}


def section(readme: list[str], start: str, end: str) -> list[str]:
    """The README's lines from the heading start up to the heading end, headings one level up so
    the site's page title stays the only top heading."""
    first, last = readme.index(start), readme.index(end)
    assert first < last, f"README.md has '{end}' before '{start}'; keep the sections in order"
    assert last - first > 3, f"README.md's '{start}' section is empty"
    body, fenced = [], False
    for line in readme[first:last]:
        fenced ^= line.startswith("```")
        body.append(heading(line[1:]) if line.startswith("##") and not fenced else line)
    return body


def heading(line: str) -> str:
    """A heading with the id GitHub gives it, so the README's links to its own sections work on
    the site too."""
    hashes, _, title = line.partition(" ")
    slug = re.sub(r"[^a-z0-9 -]", "", title.lower()).replace(" ", "-")
    assert set(hashes) == {"#"}, f"{line!r} is not a Markdown heading; pass a line beginning with one or more # characters"
    assert slug, f"the heading {line!r} has no letters or digits to make an id from; add a word or number"
    return f"{hashes} [{title}]($heading.id('{slug}'))"


def page(spec: tuple[str, str, str], body: list[str], order: int) -> str:
    """A SuperMD page: its title, description and layout, then body. order sets the date, which
    orders the pages."""
    title, description, layout = spec
    front = ["---", f'.title = "{title}",', f'.description = "{description}",', f'.date = .date("2026-10-17T00:00:0{order}"),', f'.layout = "{layout}",', "---", ""]
    assert '"' not in title + description, f"a quote in {title!r} or {description!r} would end the frontmatter string early"
    assert body, f"no content for {title}"
    return "\n".join(front + body).rstrip() + "\n"


def intro(readme: list[str]) -> list[str]:
    """The README's opening paragraphs, between its title and its first section."""
    start = readme.index("# zanity") + 1
    lines = readme[start : readme.index("## Install")]
    assert lines, f"README.md has nothing between its title, line {start}, and ## Install"
    html = [line for line in lines if line.startswith("<")]
    assert not html, f"SuperMD has no raw HTML; take {html[:2]} out of the README's opening"
    return [line for line in lines if not line.startswith("Fast, deterministic")]


def checks_of_tests() -> list[str]:
    """The test checks page: the rules that check tests, in found and asked tables."""
    when = tiers()
    rules = [r for r in zig_rules() if r.get("tests") == "true" or r.get("asks") in ("test", "fixture")]
    found = [r for r in rules if "question" not in r]
    asked = [r for r in rules if "question" in r]
    assert found and asked, "src/rules.zig marks no test rules; mark them .tests = true"
    untiered = [r["name"] for r in rules if r["tier"] not in when]
    assert not untiered, f"{untiered[:3]} in src/rules.zig have a tier tier_descriptions doesn't describe; describe it there"
    rows = [f"| `{rule['name']}` | {rule['severity']}, {when[rule['tier']]} | {rule['description']} | {rule['advice']} |" for rule in found]
    questions = []
    for rule in asked:
        settled = ", ".join(f"`{name.strip()}`" for name in rule.get("settled_by", "").split(",") if name.strip())
        questions.append(f"| `{rule['name']}` | {rule['severity']}, {when[rule['tier']]} | {rule['question']} | {settled} | {rule['advice']} |")
    return [
        f"zanity has {len(rules)} checks of test code, written out here from `src/rules.zig`, so this page always matches the binary. The [rules page]($link.page('rules')) says more about each.",
        "",
        "A test file is one named as the language's tests are, such as `test_*.py`, `*_test.go` or `*.test.ts`, or one under a `tests`, `test`, `__tests__` or `acceptance` directory of the path zanity was given. Every function in a test file that is not itself a test is a fixture or helper.",
        "",
        "# [Found in the code]($heading.id('found-in-the-code'))",
        "",
        f"These {len(found)} use syntax trees or measured test durations, with no model.",
        "",
        "| Rule | Severity | Flags | Fix |",
        "|---|---|---|---|",
        *rows,
        "",
        "# [Asked with --infer]($heading.id('asked-with-infer'))",
        "",
        f"With `--infer`, zanity asks the model these {len(asked)} questions of each test, or of each fixture and helper in a test file, except where a rule in the last column already reported there.",
        "",
        "| Rule | Severity | Question | Not asked where this reported | Fix |",
        "|---|---|---|---|---|",
        *questions,
    ]


def main() -> None:
    readme = (REPO / "README.md").read_text().splitlines()
    assert "# zanity" in readme, "README.md must start with its '# zanity' title"
    assert CONTENT.is_dir(), f"{CONTENT} is missing; the site's pages live there"
    written = {}
    for order, (name, (title, description, layout, start, end)) in enumerate(PAGES.items()):
        body = section(readme, start, end)
        if name == "guide.smd":
            body = intro(readme) + body
        written[name] = page((title, description, layout), body, order)
    written["rules.smd"] = page(("Rules", "Every rule, what it detects, and how to fix it.", "rules.shtml"), rule_reference.render_rule_reference(), 1)
    written["understanding.smd"] = page(("Understanding zanity", "Follow a finding from the code that triggers it to a tested correction.", "understanding.shtml"), render_understanding(), 2)
    written["test-checks.smd"] = page(("Test checks", "Every check zanity makes of tests, fixtures and test helpers.", "page.shtml"), checks_of_tests(), 3)
    written["coverage.smd"] = page(("Language coverage", "What each language can check, the tests that prove it, and the gaps still to close.", "coverage.shtml"), rule_coverage.render_coverage(zig_rules()), 4)
    pages = {CONTENT / name: text for name, text in written.items()}
    first, last = readme.index("## Rules"), readme.index("## Contributing")
    pages[REPO / "README.md"] = "\n".join(readme[:first + 1] + [""] + rule_reference.readme_rule_reference() + readme[last:]) + "\n"
    if sys.argv[1:] == ["--check"]:
        stale = [path for path, text in pages.items() if not path.exists() or path.read_text() != text]
        for path in stale:
            source = {"README.md": "the Rule definitions in src/rules.zig and src/catalogue_questions.zig", "rules.smd": "the Rule definitions in src/rules.zig and src/catalogue_questions.zig", "test-checks.smd": "src/rules.zig", "coverage.smd": "the rules, language manifest and golden cases"}.get(path.name, "README.md")
            print(f"{path.relative_to(REPO)} differs from its source ({source}); edit the source, then run: python3 docs/sync.py", file=sys.stderr)
        sys.exit(1 if stale else 0)
    assert not sys.argv[1:], f"unknown arguments {sys.argv[1:]}; pass nothing to write the pages or --check to compare them"
    for path, text in pages.items():
        path.write_text(text)
        print(path)


if __name__ == "__main__":
    main()
