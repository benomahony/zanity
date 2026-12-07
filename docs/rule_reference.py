"""Generate the complete rule reference from the Rule values compiled into zanity."""

from html import escape
import re

from rule_source import zig_rules, tiers

SOURCE = "https://github.com/benomahony/zanity/blob/main/"


def readme_rule_reference() -> list[str]:
    """Generate README tables explaining what each named check reports and how severe its findings are."""
    core = zig_rules()
    catalogue = zig_rules("src/catalogue_questions.zig")
    assert core and catalogue, "the README rule reference needs both core rules and catalogue questions"
    total = len(core) + len(catalogue)
    assert total == len({rule["name"] for rule in core + catalogue}), f"the {total} rules contain duplicate names"
    lines = [
        "<!-- Generated from the Rule definitions by docs/sync.py; edit the code, not this section. -->", "",
        f"All {total} built-in rules are described below. The [rule reference](https://benomahony.github.io/zanity/rules/) also includes each rule's fix, selection tier, aliases and inference question. [Coverage by language](https://benomahony.github.io/zanity/coverage/) shows which rules are tested, unsupported or not applicable.", "",
    ]
    for title, rules in (("Core rules", core), ("Catalogue questions", catalogue)):
        lines += ['<details>', f'<summary>{title} ({len(rules)})</summary>', '', '| Rule | Severity | Description |', '|---|---|---|']
        for rule in sorted(rules, key=lambda item: item["name"]):
            description = re.sub(r"([\\`*_\[\]|])", r"\\\1", rule["description"])
            lines.append(f"| [`{rule['name']}`](https://benomahony.github.io/zanity/rules/#{rule['name']}) | {rule['severity']} | {description} |")
        lines += ['', '</details>', '']
    return lines


def reference_entry(rule: dict[str, str], when: dict[str, str]) -> list[str]:
    """One rule's description, fix and metadata, with a stable anchor and source link."""
    name = rule["name"]
    description = rule["description"]
    assert description.strip(), f"{name} has no description; describe what it detects in its Rule definition"
    assert rule["tier"] in when, f"{name} has an unknown tier {rule['tier']}; describe it in rule.zig"
    severity = rule["severity"]
    fields = [("Fix", rule["advice"]), ("Selection", when[rule["tier"]])]
    if rule.get("requires_failure_policy") == "true":
        fields.append(("Required path policy", 'Only reports where a matching [paths] setting has failure_policy = "propagate".'))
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
    source = f"{SOURCE}{rule['source']}#L{rule['line']}"
    html += ['</dl>', f'<a href="{source}">Rule definition</a> · <a href="#{name}">Link to this rule</a>', '</div></details>']
    return html


def render_rule_reference() -> list[str]:
    """Generate the site's reference for each named check: what it reports, its severity and advice for fixing a finding."""
    core = zig_rules()
    catalogue = zig_rules("src/catalogue_questions.zig")
    when = tiers()
    total = len(core) + len(catalogue)
    names = {rule["name"] for rule in core + catalogue}
    assert len(names) == total, f"the {total} Rule definitions contain duplicate names"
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
            html += reference_entry(rule, when)
        html.append('</section>')
    html += ['</div>', '<p id="rule-empty" hidden>No rules match these filters. Try a broader search or reset the filters.</p>']
    return [
        f"All **{total} rules** are documented here from their definitions in code: {len(core)} core rules and {len(catalogue)} catalogue questions. Expand a rule for its fix and settings, or see [coverage by language]($link.page('coverage')) for its support and test gaps.", "",
        "Selection describes the rule's default tier. Model questions require `--infer`; embedding comparisons require `--semantic`, as their descriptions specify. A rule with a model question may also have deterministic checks that run without a model.", "",
        "```=html", *html, "```", "",
        "Descriptions and fixes live beside the rules in `src/rules.zig` and `src/catalogue_questions.zig`. The latter is generated by `catalogue/questions.py`. Run `python3 docs/sync.py` after changing the definitions; the documentation check rejects missing descriptions or stale pages.",
    ]
