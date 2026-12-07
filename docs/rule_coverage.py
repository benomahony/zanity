"""Static charts and an interactive rule matrix for the generated language coverage page."""

from collections import Counter
from html import escape

from coverage_data import SHORT_LABELS, STATES, coverage, coverage_percent
from rule_source import zig_rules

def overview(rules: list[dict], adapters: list[dict]) -> list[str]:
    """Summary counts and equal-scale language bars, with every segment labelled in text."""
    counts = sum((adapter["counts"] for adapter in adapters), Counter())
    rule_count = len(rules)
    states = STATES.items()
    assert sum(counts.values()) == len(rules) * len(adapters), "each rule must have exactly one status in each language"
    assert counts["covered"] > 0, f"the coverage report has {counts['covered']} tested language/rule pairs; expected at least one"
    applicable = sum(counts.values()) - counts["not-applicable"]
    html = [
        '<div class="coverage-stats">',
        f'<div class="coverage-stat primary"><span class="coverage-eyebrow">Backed by a golden test</span><strong>{coverage_percent(counts)}<span>%</span></strong><span>{counts["covered"]:,} of {applicable:,} applicable language–rule pairs</span></div>',
        f'<div class="coverage-stat"><span class="coverage-eyebrow">In this report</span><strong>{len(adapters)}<span> languages</span></strong><span>{rule_count} language-sensitive rules</span></div>',
        f'<div class="coverage-stat"><span class="coverage-eyebrow">Test gaps</span><strong class="coverage-amber">{counts["untested"]}</strong><span>Supported pairs still needing a golden test</span></div>',
        f'<div class="coverage-stat"><span class="coverage-eyebrow">Implementation gaps</span><strong class="coverage-red">{counts["unsupported"]}</strong><span>Applicable pairs not yet supported</span></div>',
        '</div>',
        '<figure class="coverage-chart" aria-labelledby="language-chart-title">',
        f'<figcaption id="language-chart-title"><strong>Coverage by language</strong><span>{rule_count} rules per language</span></figcaption>',
        '<ul class="coverage-legend">',
    ]
    for state, (label, symbol, note) in states:
        html.append(f'<li title="{escape(note)}"><span class="coverage-key {state}" aria-hidden="true">{symbol}</span>{label}</li>')
    html += ['</ul>', '<div class="coverage-chart-head" aria-hidden="true"><span>Language</span><span>Share of all rules</span><span>Tested / applicable</span></div>']
    for adapter in sorted(adapters, key=lambda item: (-float(coverage_percent(item["counts"])), item["label"])):
        counts = adapter["counts"]
        state_counts = [(state, counts[state], label) for state, (label, _, _) in states]
        breakdown = ", ".join(f"{count} {label.lower()}{'s' if state == 'untested' and count != 1 else ''}" for state, count, label in state_counts)
        html.append(f'<div class="coverage-language"><a class="coverage-language-name" data-select-language="{adapter["name"]}" href="#rule-matrix">{escape(adapter["label"])}</a><div class="coverage-track" role="img" aria-label="{escape(adapter["label"] + ": " + breakdown)}">')
        for state, count, label in state_counts:
            if count:
                html.append(f'<span class="{state}" style="width:{count / rule_count * 100:.4f}%" title="{count} {label.lower()}"></span>')
        applicable = rule_count - counts["not-applicable"]
        html += [f'</div><div class="coverage-ratio"><strong>{coverage_percent(counts)}%</strong><span>{counts["covered"]} / {applicable}</span></div>', f'<p class="coverage-breakdown">{escape(breakdown)}</p></div>']
    html += ['<p class="coverage-chart-note">Percentages = tested ÷ applicable. Unsupported rules count as gaps; not-applicable rules are excluded from the percentage.</p>', '</figure>']
    return html


def matrix(rules: list[dict], adapters: list[dict]) -> list[str]:
    """A static matrix with source links; optional JavaScript filters and explains each cell."""
    assert rules and adapters, f"a rule matrix needs rules and languages, got {len(rules)} rules and {len(adapters)} languages"
    assert all(len(adapter["cells"]) == len(rules) for adapter in adapters), f"all {len(adapters)} languages need exactly {len(rules)} rule cells"
    html = [
        '<form class="coverage-filters" id="coverage-filters" hidden role="search" aria-label="Filter rule coverage">',
        '<label class="coverage-search">Find a rule<input type="search" id="coverage-search" placeholder="e.g. assertion, secret, thread…" autocomplete="off" aria-controls="coverage-table"></label>',
        '<label>Language<select id="coverage-language" aria-controls="coverage-table"><option value="all">All languages</option>',
    ]
    for adapter in adapters:
        html.append(f'<option value="{adapter["name"]}">{escape(adapter["label"])}</option>')
    html += ['</select></label>', '<label>Status<select id="coverage-status" aria-controls="coverage-table"><option value="all">All statuses</option><option value="gaps">All gaps</option>']
    for state, (label, _, _) in STATES.items():
        html.append(f'<option value="{state}">{label}</option>')
    html += [
        '</select></label><button type="reset">Reset</button></form>',
        f'<p class="coverage-results" id="coverage-results" role="status">{len(rules)} rules · {len(adapters)} languages</p>',
        '<aside class="coverage-detail" id="coverage-detail" aria-live="polite" aria-atomic="true" hidden><span class="coverage-eyebrow" id="coverage-detail-status">Rule details</span><strong id="coverage-detail-title">Select a cell to see the rule, its test or the reason for its gap.</strong><p id="coverage-detail-description" hidden></p><p id="coverage-detail-note">Every status links back to the repository.</p><a id="coverage-detail-source" hidden>View source ↗</a> <a id="coverage-detail-rule" hidden>Full rule reference ↗</a></aside>',
        '<div class="coverage-table-wrap" role="region" aria-label="Rule coverage matrix, scroll for more rules and languages" tabindex="0">',
        '<table id="coverage-table"><caption class="coverage-sr-only">Language-sensitive rules, including production rules. Tested, test gap, unsupported or not applicable for each language.</caption><thead><tr><th scope="col">Rule</th>',
    ]
    for adapter in adapters:
        label = SHORT_LABELS.get(adapter["name"], adapter["label"])
        html.append(f'<th scope="col" data-language="{adapter["name"]}" data-label="{escape(adapter["label"])}"><abbr title="{escape(adapter["label"])}">{label}</abbr></th>')
    html.append('</tr></thead><tbody>')
    for rule in rules:
        name = rule["name"]
        tier = "production" if rule["tier"] == "production" else "default"
        html.append(f'<tr data-rule="{name}"><th scope="row"><a href="../rules/#{name}" title="{escape(rule["description"])}">{name}</a><small>{rule["severity"]} · {tier}</small></th>')
        for adapter in adapters:
            state, reason, source = adapter["cells"][name]
            label, symbol, _ = STATES[state]
            accessible = escape(f'{adapter["label"]}: {name} — {label}')
            html.append(f'<td data-language="{adapter["name"]}" data-status="{state}"><a class="coverage-cell {state}" href="{escape(source)}" title="{escape(reason)}" aria-label="{accessible}"><span aria-hidden="true">{symbol}</span></a></td>')
        html.append('</tr>')
    html += ['</tbody></table></div>', '<p class="coverage-empty" id="coverage-empty" hidden>No rules match these filters. Try a broader search or reset the filters.</p>']
    return html


def render_coverage(rules: list[dict]) -> list[str]:
    """The complete generated SuperMD page, including its definitions and maintenance path."""
    tracked, adapters = coverage(rules)
    questions = zig_rules("src/catalogue_questions.zig")
    assert len(tracked) <= len(rules), f"{len(tracked)} language-sensitive rules must be a subset of the {len(rules)} core rules"
    assert questions, "src/catalogue_questions.zig has no inference questions"
    return [
        "```=html", *overview(tracked, adapters), "```", "",
        "# [Explore the rules]($heading.id('rule-matrix'))", "",
        "Find your language, inspect the gaps, or follow a tested rule to its golden expectation. Each cell has a symbol as well as a colour; select it for the evidence or the exact reason the rule is omitted.", "",
        "```=html", *matrix(tracked, adapters), "```", "",
        "# [What these numbers mean]($heading.id('reading-coverage'))", "",
        "A **tested** pair has at least one golden case whose expected output names that rule in that language. It proves the rule reports a finding for that case; it does not measure line coverage or promise every possible form of the mistake is detected.", "",
        "A **test gap** means the rule runs in that language but has no golden expectation yet. **Unsupported** means the rule applies, but its implementation is missing in that language. **Not applicable** means the language lacks the relevant construct or already prevents the mistake. The manifest records the reason for each omission.", "",
        f"The matrix covers all **{len(tracked)} language-sensitive rules**, including those enabled with `--production`. It uses the same boundary as `src/coverage.zig`: rules with capture requirements or a finding pattern, excluding model questions. The other {len(rules) - len(tracked)} core rules and {len(questions)} catalogue inference questions are outside this measure; see [every rule]($link.page('rules')) for those checks and when they run.", "",
        "# [Closing a gap]($heading.id('closing-a-gap'))", "",
        "For a test gap, add a case under `tests/golden/` that expects the rule in that language. For an unsupported rule, implement its captures or analysis, add the golden case, and remove the omission from `languages/manifest.zon`. Then regenerate the gap list and this page:", "",
        "```sh", "zig build coverage", "python3 docs/sync.py", "zig build test", "```", "",
        "Existing languages cannot gain new test gaps: the coverage ratchet rejects them. `python3 docs/sync.py --check` validates the rule definitions, language manifest, gap list and golden expectations used to render this page, so the published report stays tied to the code.",
    ]
