"""Generate the complete rule reference from the Rule values compiled into zanity."""

from html import escape
import json
from pathlib import Path

from rule_source import zig_rules, tiers

SOURCE = "https://github.com/benomahony/zanity/blob/main/"
VOLUME_DATA = "evidence/volume/active-public-pilot.json"


def public_flag_counts() -> dict[str, str]:
    """Summarize flagged lines and repository counts from the recorded pilot."""
    path = Path(__file__).resolve().parent.parent / VOLUME_DATA
    sample = json.loads(path.read_text())
    repositories = sample["repositories"]
    assert len({row["id"] for row in repositories}) == len(repositories), path
    checked = [row["flagged_source_lines"] for row in repositories if row["status"] == "checked"]
    checked_count, drawn_count = len(checked), len(repositories)
    assert 0 < checked_count <= drawn_count, path
    labels = {}
    for name in sample["rules"]:
        counts = [row.get(name, 0) for row in checked]
        assert all(isinstance(count, int) and count >= 0 for count in counts), (name, path)
        sites, affected = sum(counts), sum(count > 0 for count in counts)
        labels[name] = f"{sites:,} flagged source lines in {affected:,} of {checked_count:,} checked public repositories ({drawn_count:,} drawn)."
        largest = max(counts)
        if largest > 0 and largest * 2 > sites:
            labels[name] += f" One repository accounts for {largest:,} of those lines."
    return labels


def reference_entry(rule: dict[str, str], when: dict[str, str], volume: str | None) -> list[str]:
    """One rule's description, fix and metadata, with a stable anchor and source link."""
    name = rule["name"]
    description = rule["description"]
    assert description.strip(), f"{name} has no description; describe what it detects in its Rule definition"
    assert rule["tier"] in when, f"{name} has an unknown tier {rule['tier']}; describe it in rule.zig"
    severity = rule["severity"]
    fields = [("Fix", rule["advice"]), ("Selection", when[rule["tier"]])]
    if rule.get("alias"):
        fields.append(("Alias", rule["alias"]))
    if rule.get("catalogue"):
        fields.append(("Catalogue families", rule["catalogue"]))
    if rule.get("question"):
        fields += [("Question with --infer", rule["question"]), ("Asked about", rule.get("asks", "errors"))]
    if rule.get("settled_by"):
        fields.append(("Question already answered by", rule["settled_by"]))
    html = [
        f'<details class="rule-entry" id="{name}" data-severity="{severity}">',
        f'<summary><span class="rule-heading"><code>{name}</code><span class="rule-severity {severity}">{severity}</span></span><span class="rule-description">{escape(description)}</span></summary>',
        '<div class="rule-body"><dl>',
    ]
    for label, value in fields:
        html.append(f'<dt>{label}</dt><dd>{escape(value)}</dd>')
    if volume is None:
        html.append("<dt>Public GitHub volume</dt><dd>Not measured yet.</dd>")
    else:
        html.append(f'<dt>Public GitHub volume</dt><dd>{escape(volume)} <a href="{SOURCE}{VOLUME_DATA}">Pilot data and pins</a></dd>')
    source = f"{SOURCE}{rule['source']}#L{rule['line']}"
    html += ['</dl>', f'<a href="{source}">Rule definition</a> · <a href="#{name}">Link to this rule</a>', '</div></details>']
    return html


def render_rule_reference() -> list[str]:
    """Generate the site's reference for each named check: what it reports, its severity and advice for fixing a finding."""
    core = zig_rules()
    catalogue = zig_rules("src/catalogue_questions.zig")
    when = tiers()
    volume = public_flag_counts()
    total = len(core) + len(catalogue)
    names = {rule["name"] for rule in core + catalogue}
    assert len(names) == total, f"the {total} Rule definitions contain duplicate names"
    assert volume.keys() <= names, f"Volume data names unknown rules: {volume.keys() - names}"
    assert core and catalogue, "the rule reference needs both core rules and catalogue questions"
    html = [
        '<form id="rule-filters" class="rule-filters" hidden role="search" aria-label="Find a rule">',
        '<label>Find a rule<input type="search" id="rule-search" placeholder="Search names, descriptions or fixes" autocomplete="off" aria-controls="rule-list"></label>',
        '<label>Severity<select id="rule-severity" aria-controls="rule-list"><option value="all">All severities</option><option value="error">Error</option><option value="warning">Warning</option><option value="information">Information</option></select></label>',
        '<button type="reset">Reset</button></form>',
        f'<p id="rule-results" class="rule-results" role="status">{total} rules</p>',
        '<div id="rule-list">',
    ]
    groups = [("core-rules", "Core rules", core), ("catalogue-questions", "Catalogue questions", catalogue)]
    for anchor, title, rules in groups:
        html += [f'<section class="rule-group" id="{anchor}">', f'<h2>{title} <span>{len(rules)}</span></h2>']
        for rule in sorted(rules, key=lambda item: item["name"]):
            html += reference_entry(rule, when, volume.get(rule["name"]))
        html.append('</section>')
    html += ['</div>', '<p id="rule-empty" hidden>No rules match these filters. Try a broader search or reset the filters.</p>']
    return [
        f"All **{total} rules** are documented here from their definitions in code: {len(core)} core rules and {len(catalogue)} catalogue questions. Expand a rule for its fix and settings, or see [coverage by language]($link.page('coverage')) for its support and test gaps.", "",
        "Selection describes the rule's default tier. Model questions require `--infer`; embedding comparisons require `--semantic`, as their descriptions specify. A rule with a model question may also have deterministic checks that run without a model.", "",
        "Public GitHub volume counts distinct source lines a rule flagged in pinned checkout samples. The pilot draws repositories from fixed [GH Archive](https://www.gharchive.org/) activity windows, not from known positives. Unavailable checkouts are not counted as zero. These are detector flags, not verified defects or a total for all of GitHub.", "",
        "```=html", *html, "```", "",
        "Descriptions and fixes live beside the rules in `src/rules.zig` and `src/catalogue_questions.zig`. The latter is generated by `catalogue/questions.py`. Run `python3 docs/sync.py` for a local site preview. The test build regenerates these pages and checks them against the compiled rules.",
    ]
