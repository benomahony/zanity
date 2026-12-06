"""Explain zanity through code examples verified by the golden test runner."""

from pathlib import Path
from html import escape
import re

from rule_source import REPO, zig_rules

EXAMPLES = (
    ("swallowed-error", "swallowed", "Keep failures visible",
     "If reading the receipt raises an operating system error, this handler discards it. The caller receives no explanation of the failed read.",
     "Let the exception reach a caller that can handle it. If this function owns recovery, give it an explicit recovery path instead."),
    ("constant-test-assertion", "test_total", "Check the behaviour the test promises",
     "This test checks arithmetic on literal values. It passes without calling the invoice calculation, so a broken calculation cannot make it fail.",
     "Call the calculation and compare its result with an independently chosen expected value. Changing the calculation to return the wrong total now fails the test."),
    ("sql-built-from-strings", "query", "Keep input separate from query instructions",
     "The email becomes part of a Structured Query Language (SQL) expression. A quote inside that value can change how the database interprets the query.",
     "Pass the email as a parameter. The database driver treats it as a value, including any quotes it contains."),
)


def example_source(stem: str, rule: str, corrected: bool) -> tuple[str, list[str]]:
    """Read the source and expected findings that prove an example triggers its named check or resolves it."""
    assert stem and Path(stem).name == stem, f"example {stem!r} must name one fixture inside tests/golden/docs"
    path = REPO / "tests/golden/docs" / f"{stem}{'_ok' if corrected else ''}.py"
    code = path.read_text()
    expected = path.with_suffix(".expected").read_text().splitlines()
    assert code.strip() and expected[0] == f"rules: {rule}", f"{path} needs code and an expectation for {rule}"
    findings = expected[2:]
    assert (not findings) if corrected else (len(findings) == 1 and findings[0].endswith(f"[{rule}]")), f"{path} must {'resolve' if corrected else 'trigger'} {rule}"
    return code, findings


def worked_examples(rules: dict[str, dict[str, str]]) -> list[str]:
    """Show each named check's finding, repair advice and verified input before and after a correction."""
    assert all(name in rules for name, *_ in EXAMPLES), f"examples name unknown rules: {[name for name, *_ in EXAMPLES if name not in rules]}"
    assert len(EXAMPLES) == len({name for name, *_ in EXAMPLES}), "each worked example must explain a different rule"
    lines = ["# [See what changes]($heading.id('examples'))", "",
             "These Python examples come directly from zanity's test fixtures. Each pair is checked for the named rule: the first produces the finding shown, and the corrected version produces none for that rule.", ""]
    for name, stem, title, reason, change in EXAMPLES:
        before, findings = example_source(stem, name, False)
        after, _ = example_source(stem, name, True)
        lines += [f"## [{title}]($heading.id('{name}'))", "", reason, "",
                  "**Code that triggers the rule**", "", "```python", before.rstrip(), "```", "",
                  "**Finding**", "", "```console", *findings, "```", "",
                  f"**Advice:** {rules[name]['advice']}", "", change, "",
                  "**Corrected code**", "", "```python", after.rstrip(), "```", "",
                  "```=html",
                  f'<p>Read the <a href="../rules/#{escape(name)}"><code>{escape(name)}</code> reference</a> or inspect <a href="https://github.com/benomahony/zanity/blob/main/tests/golden/docs/{stem}.py">the tested source</a>.</p>',
                  "```", ""]
    return lines


def analysis_modes() -> list[str]:
    """Explain how syntax checks, embedding comparisons and model questions reach a finding."""
    embedding = (REPO / "src/embed.zig").read_text()
    declarations = re.findall(r'^pub const (default_url|default_model) = "([^"]+)";', embedding, re.M)
    defaults = dict(declarations)
    assert set(defaults) == {"default_url", "default_model"}, f"embed.zig declares {list(defaults)}; the setup explanation needs both the default endpoint and model"
    assert len(declarations) == len(defaults), f"embed.zig repeats an embedding default in {declarations}; each setting must have one value"
    return [
        "# [Understand the analysis modes]($heading.id('analysis-modes'))", "",
        "Zanity reads source and project configuration. It does not run your application or its tests. A finding identifies a pattern to inspect and gives advice for correcting it.", "",
        "| Analysis | What it uses | What it can establish | How it runs |",
        "|---|---|---|---|",
        "| Structural checks | Syntax trees, names, calls, imports and configuration | A concrete pattern, such as an empty error handler, a fixed assertion result or a dependency cycle | The normal check; no model service is needed |",
        "| Semantic comparisons | Numerical representations of names, documentation and function bodies, called embeddings | Similarity or disagreement, such as two helpers expressing the same behaviour | Add `--semantic` and configure an embeddings server |",
        "| Model questions | Source for a function, test, file or other selected unit, plus a specific question | A judgement about intent, such as whether retrying an operation repeats a side effect | Add `--infer` and configure a decision model |", "",
        "The flags can be combined. `[semantic] enabled = true` and `[infer] enabled = true` in `zanity.toml` also enable the corresponding analysis on ordinary checks. Both services can run on your machine; a remote service receives the text needed for its analysis. Embeddings and model answers are cached and reused when their inputs are unchanged.", "",
        f"The default embeddings endpoint is `{defaults['default_url']}`, using `{defaults['default_model']}`. Start a compatible server before enabling `--semantic`, or set `[semantic] url` and `model` for your server.", "",
        "`--production` selects the additional production rules, including assertion and resource constraints. It does not turn on either model service. `--all` displays every finding; it does not select additional rules.", "",
        "An embedding similarity or a model judgement is evidence to inspect alongside the code. Follow the reported condition through the relevant paths and check the behaviour with a test.", "",
        "The [setup guide]($link.page('guide')) explains model configuration, the editor integration and continuous integration.", "",
    ]


def render_understanding() -> list[str]:
    """Teach what zanity's named checks report, how to repair a finding and which analysis produced it."""
    core = zig_rules()
    catalogue = zig_rules("src/catalogue_questions.zig")
    rules = {rule["name"]: rule for rule in core + catalogue}
    assert len(rules) == len(core) + len(catalogue), "the introduction needs distinct names for every rule"
    assert core and catalogue, "the introduction describes both structural checks and catalogue questions"
    return [
        "Zanity checks source code, tests and project configuration for defects that can survive compilation and a passing test suite. Each finding names the check, points to the code and explains a correction.", "",
        "Start with the examples below to see the difference between detecting a pattern and proving a program correct. Then choose the analysis your project needs and read the reference for an individual finding.", "",
        "# [Run your first check]($heading.id('first-check'))", "",
        "After [installing zanity]($link.page('guide')), run this from your repository root:", "",
        "```sh", "zanity check . --all --agent=false", "```", "",
        "This displays every finding in the human report. Zanity reads `zanity.toml` when present, so check its selected rules and model settings when comparing results between projects.", "",
        "| Part of a finding | What it tells you |",
        "|---|---|",
        "| File, line and column | Where to inspect the code |",
        "| Rule name | The check that reported it; use this name in the rule reference |",
        "| Error, warning or information | The severity assigned to that rule |",
        "| Message | The condition found at that location |",
        "| Fix or advice | The change to make or the behaviour to verify |", "",
        "Correct the code, run its tests, then rerun zanity. For a build gate, use `zanity check . --fail-on warning` so findings fail the command. Review changes made by `--fix`; some repairs require your knowledge of the intended behaviour.", "",
        *worked_examples(rules), *analysis_modes(),
        "# [Find the checks relevant to your code]($heading.id('find-checks'))", "",
        "| If you are investigating | Start with |",
        "|---|---|",
        "| Tests that pass without exercising the intended behaviour | [Test checks]($link.page('test-checks')) |",
        "| A particular finding, such as a swallowed error or an unsafe query | [Search the rule reference]($link.page('rules')) |",
        "| Names that disagree across a project | `non-canonical-term`, `term-doc-mismatch` and `name-drift` in the rule reference |",
        "| Language support or a missing finding | [Coverage by language]($link.page('coverage')) |", "",
        f"The reference contains **{len(rules)} named checks**: {len(core)} core rules and {len(catalogue)} catalogue questions. A rule being listed does not mean it runs in every language or analysis mode. Check its selection tier, any model question and its language coverage.", "",
        "The coverage matrix distinguishes a tested case, a supported rule still missing a test, an unsupported implementation and a construct that does not apply to the language. A tested case establishes the result for that example, rather than a guarantee that every form of the defect is detected.",
    ]
