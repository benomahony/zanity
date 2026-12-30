"""Generate the complete rule reference from the Rule values compiled into zanity."""

from html import escape

from rule_explanations import example_files, rule_explanations
from rule_source import zig_rules, tiers

SOURCE = "https://github.com/benomahony/zanity/blob/main/"


def example_html(explanation: dict[str, str]) -> list[str]:
    """The files a rule reports, then the same files fixed."""
    assert explanation.keys() >= {"reported", "fixed"}, f"an explanation needs its reported and fixed files, but has {sorted(explanation)}"
    html = []
    for title, version in (("Reported", "reported"), ("Fixed", "fixed")):
        for path, code in example_files(explanation[version]):
            html += [f"<p>{title}, <code>{escape(path)}</code>:</p>", f"<pre><code>{escape(code.rstrip())}</code></pre>"]
    assert not explanation["reported"] or html, "an explanation with a reported example rendered no files"
    return html


def reference_entry(rule: dict[str, str], when: dict[str, str], explanation: dict[str, str] | None) -> list[str]:
    """One rule's description, fix, explanation and metadata, with a stable anchor and source link."""
    name = rule["name"]
    description = rule["description"]
    assert description.strip(), f"{name} has no description; describe what it detects in its Rule definition"
    assert rule["tier"] in when, f"{name} has an unknown tier {rule['tier']}; describe it in rule.zig"
    severity = rule["severity"]
    fields = [("Fix", rule["advice"]), ("Selection", when[rule["tier"]])]
    if explanation:
        fields[:0] = [("What goes wrong", explanation["consequence"])]
        fields.insert(2, ("If your code is right", explanation["already_right"]))
    if rule.get("fixable"):
        fields.append(("Automatic fix", "zanity check --fix can repair some findings"))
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
    html += ['</dl>', *(example_html(explanation) if explanation else []), f'<a href="{source}">Rule definition</a> · <a href="#{name}">Link to this rule</a>', '</div></details>']
    return html


def render_rule_reference() -> list[str]:
    """Generate the site's reference for each named check: what it reports, its severity and advice for fixing a finding."""
    core = zig_rules()
    catalogue = zig_rules("src/catalogue_questions.zig")
    when = tiers()
    explained = rule_explanations()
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
            html += reference_entry(rule, when, explained.get(rule["name"]))
        html.append('</section>')
    html += ['</div>', '<p id="rule-empty" hidden>No rules match these filters. Try a broader search or reset the filters.</p>']
    return [
        f"All **{total} rules** are documented here from their definitions in code: {len(core)} core rules and {len(catalogue)} catalogue questions. Expand a rule for its fix, why it matters and an example, or run `zanity explain <rule>` in a terminal, or see [coverage by language]($link.page('coverage')) for its support and test gaps.", "",
        "Selection describes the rule's default tier. Model questions require `--infer`; embedding comparisons require `--semantic`, as their descriptions specify. A rule with a model question may also have deterministic checks that run without a model.", "",
        "```=html", *html, "```", "",
        "Descriptions and fixes live beside the rules in `src/rules.zig` and `src/catalogue_questions.zig`, and explanations and examples in `src/explanations.md`. `src/catalogue_questions.zig` is generated by `catalogue/questions.py`. Run `python3 docs/sync.py` for a local site preview. The test build regenerates these pages and checks them against the compiled rules.",
    ]
