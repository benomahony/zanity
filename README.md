<p align="center"><img src="zanity_logo.png" alt="zanity: zanity check" width="560"></p>

# zanity

Fast, deterministic sanity checks for code written by people and agents.

Coding agents write code that compiles, passes its tests and looks fine in a diff. zanity finds the mistakes that survive all three: tests that mock the code they claim to check, error handlers that make failures vanish, `|| true` and `continue-on-error` keeping CI green, error messages that don't say what failed, and the same helper written again under a new name in every session. It checks Python, TypeScript, JavaScript, Go, Rust, Java, C#, Swift, Lua and Zig, and tells the agent, or you, how to fix each finding. [Why zanity](https://benomahony.github.io/zanity/) walks through each class of error it removes.

It parses each file once with [tree-sitter](https://tree-sitter.github.io) and runs every rule in a single pass, so checking a whole repository takes moments. It is one static binary with no runtime to install, and checking never touches the network, unless you add `--infer` to have a language model judge what code structure can't, such as whether an error message misleads.

```console
$ zanity check src
src/billing.py:12:5  error    assertion-density  'charge' has 0 assertions that can catch a bug; it needs at least 2
src/billing.py:31:5  error    assertion-density  'refund' has 1 assertion that can catch a bug; it needs at least 2
src/billing.py:40:9  warning  unbounded-loop     'while True' has no bound

╭────────────────┬────────┬──────────┬───────────────────╮
│ File           │ Errors │ Warnings │ Most common       │
├────────────────┼────────┼──────────┼───────────────────┤
│ src/billing.py │      2 │        1 │ assertion-density │
├────────────────┼────────┼──────────┼───────────────────┤
│ TOTAL          │      2 │        1 │ assertion-density │
╰────────────────┴────────┴──────────┴───────────────────╯
zanity: 2 errors and 1 warning in 1 of 14 files
```

## Install

On macOS or Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/benomahony/zanity/main/install.sh | sh
```

It downloads the binary for your machine from the [latest release](https://github.com/benomahony/zanity/releases/latest), checks it against the SHA-256 GitHub lists for the release, and puts it in `~/.local/bin`, telling you if that isn't on your `PATH` yet. `ZANITY_VERSION=0.1.0` installs a particular release; `ZANITY_INSTALL_DIR` puts it somewhere else.

On Windows, in PowerShell:

```powershell
New-Item -ItemType Directory -Force "$HOME\bin" | Out-Null
Invoke-WebRequest -OutFile "$HOME\bin\zanity.exe" "https://github.com/benomahony/zanity/releases/latest/download/zanity-windows-x86_64.exe"
```

### Upgrading

```sh
zanity upgrade            # replace this zanity with the latest release
zanity upgrade --dry-run  # say which release that would be, and change nothing
zanity upgrade --to 0.1.4 # install that release instead, even an older one
```

It checks the download against the SHA-256 GitHub lists for the release before it replaces the running binary, and leaves it untouched if anything fails. Set `GITHUB_TOKEN` if GitHub's rate limit for anonymous requests gets in the way. A zanity installed by mise or Homebrew is left to that tool to upgrade, and one built from source needs `--to`, since `dev` is no release.

When a newer release is out, `zanity check` ends with a line saying so, naming the command that installs it. It asks GitHub at most once an hour, and again as soon as you run a release newer than the one it last heard of, while the check runs, keeps the answer in `~/.cache/zanity/latest-release`, and waits at most half a second for it once the check is done. The line appears only on a terminal: never in `--agent`, `--json`, `--plain` or `--quiet` output, piped output, a build from source, or when `CI` or `ZANITY_NO_UPDATE_NOTIFIER` is set.

If you use [mise](https://mise.jdx.dev), `mise use -g github:benomahony/zanity` installs and updates it, as does [eget](https://github.com/zyedidia/eget) with `eget benomahony/zanity`. Or download `zanity-<os>-<arch>` from the release page yourself: it is a single file with nothing else to install, and the Linux builds are static, so they run on any distribution.

### From source

Building needs [Zig](https://ziglang.org/download/) at the version in `build.zig.zon`'s `minimum_zig_version`, currently a 0.17.0 nightly. Every grammar and library is vendored or fetched by the build.

```sh
git clone https://github.com/benomahony/zanity
cd zanity
zig build
./zig-out/bin/zanity --version
```

`zig build` installs a ReleaseSafe zanity, as fast as a release; the tests build Debug, which compiles quickest. `-Doptimize=` sets both.
To run it through the build, put arguments after `--`, for example
`zig build -Doptimize=fast run -- check src`.

## Getting started in a project

Run it from the root of your repository:

```sh
zanity check .
```

It checks every file in a language it knows, skipping whatever `.gitignore` ignores, dot directories and build output. Each finding says what is wrong and how to fix it. Many can be fixed for you:

```sh
zanity check . --fix
```

`--fix` makes only changes that can't alter what the code does, such as moving a declaration into the block that uses it or adding a message to an assertion. Where only a person knows something, like why an assertion must hold, it leaves a `TODO` comment for you to fill in.

Then write a `zanity.toml` to say what zanity should check:

```sh
zanity init
```

It writes every setting with notes on what it does, excludes the vendored and fixture directories it finds, such as `vendor/` and `tests/fixtures/`, and ends with a `[rules]` table that turns on `select = ["all"]` and lists every rule with its severity and how to fix what it finds, ready to uncomment into `disable`. Delete or change what you don't need; `--force` replaces an existing file. `zanity init --minimal` writes the same settings with none of the notes or the rule list.

Once `zanity check .` is clean, keep it that way with `--fail-on warning`, which fails on warnings as well as errors. That is what a pre-commit hook or CI should run.

When the deterministic checks pass, try `--infer` to have a language model judge your error messages too; see [Judging what structure can't settle with `--infer`](#judging-what-structure-cant-settle-with---infer).

### Pre-commit

With [pre-commit](https://pre-commit.com), add this to `.pre-commit-config.yaml` (zanity must be installed and on your `PATH`):

```yaml
repos:
  - repo: https://github.com/benomahony/zanity
    rev: v0.1.0  # the release you installed
    hooks:
      - id: zanity         # zanity check . --fail-on warning
      # - id: zanity-fix   # applies fixes first, then fails on anything left
```

The hook checks the whole repository rather than only the staged files, because some rules compare files with each other (a name spelled two ways in two files, a function calling itself through another file).

Without pre-commit, a plain git hook does the same:

```sh
printf '#!/bin/sh\nexec zanity check . --fail-on warning\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
```

### GitHub Actions

```yaml
jobs:
  zanity:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: benomahony/zanity@v0.1.0
        # with:
        #   version: 0.1.0                   # default: the latest release
        #   args: check src --fail-on warning  # default: check . --fail-on warning
```

The action downloads the release binary for the runner and fails the job on any finding. To include `--infer`, store your TypeSafe key as a repository secret and pass it in:

```yaml
      - uses: benomahony/zanity@v0.1.0
        with:
          args: check . --fail-on warning --infer
        env:
          TYPESAFE_API_KEY: ${{ secrets.TYPESAFE_API_KEY }}
```

For [`--semantic`](https://benomahony.github.io/zanity/guide/#comparing-meanings-with---semantic), set `semantic: true`. The action then runs EmbeddingGemma 2 on `llama-server` on the runner, so no code leaves it, and adds `--semantic` to a `check`:

```yaml
      - uses: benomahony/zanity@v0.1.0
        with:
          semantic: true
```

The first run builds `llama-server` and downloads the model (Q8_0, 310 MB), about four minutes, then caches both with `actions/cache`, so later runs start the server in seconds. The vectors are cached too, so only the first run embeds every function, which on a hosted runner's CPU takes about 25 minutes for zanity's own 4,000 texts; after that a run embeds only what changed. It needs a Linux or macOS runner. `scripts/semantic-server` is the same setup, and runs on your own machine too.

## Usage

```sh
zanity init                                   # write a zanity.toml with every setting explained
zanity check                                  # check the current directory
zanity check src tests                        # check some paths
zanity check . --rules recursion,long-function   # run only these rules
zanity check . --rules all                    # every rule, as --production runs
zanity check . --production                   # every rule, adding those such as assertion density
zanity check . --fail-on warning              # exit 1 on warnings too
zanity check . --fix                          # apply the fixes zanity can make, then report the rest
zanity check . --watch                        # check again on every save, until Ctrl-C
zanity check . --json                         # a JSON array, one object per finding
zanity check . --plain                        # stable key=value lines for scripts
zanity check . --agent                        # findings laid out for a coding agent to act on
zanity check . --all                          # every finding, one path:line:column line each
zanity check . --statistics                   # how many findings each rule made, most first
zanity check . --infer                        # also have a language model judge error messages
zanity check . --semantic                        # also compare what names, docstrings and bodies mean
zanity search "retry a failed payment"        # find code by what it does, as path:line:col: text
zanity lsp                                    # serve findings and fixes to an editor
zanity help check                             # every option
```

`check` exits 0 when nothing fired, 1 when an error-level rule fired (or any rule, with `--fail-on warning`), and 2 on a usage error such as a mistake in `zanity.toml`. Findings go to stdout and the one-line summary to stderr, so output can be piped cleanly. On a terminal the report reads like a coverage report: the first ten findings, errors first, one line each, then a table of the files with the most errors and warnings and the rule that fired most in each, the rest of the files on one row, and a total. How to fix each finding is in `--agent`, `--plain` and `--json`; when zanity can make the fix itself, `--json` and `--plain` also give the edit, as `edit_start` and `edit_end` (byte offsets into the file) and `edit_text`, its replacement. A progress line shows how far a long run has got; `-q` hides it, and it never appears in piped output. `--no-color` or `NO_COLOR` turns colour off. `--watch` checks again whenever a file it checks, or `zanity.toml`, is saved, added or removed: the operating system reports the change (FSEvents on macOS, inotify on Linux, directory change notifications on Windows), so nothing is polled, and writes to ignored files such as build output don't start a check. The checker and its workers stay resident between saves, while the cache means only changed files are parsed again; whole-project rules are recomputed from all cached facts. Each check prints the `--agent` report, each finding's line, column and fix, unless `--json` or `--plain` is given. Each check reads `zanity.toml` afresh, but which files are watched is settled when `--watch` starts, so restart it after changing `exclude`. `--infer` and `--fix` use isolated reruns because they have external or mutating state.

`--agent` writes for a coding agent, in about 1% of the bytes of the terminal report once a run has more than a handful of findings: the totals and the command to run next, then the first findings in rule order, errors first, each as `line:column` and its own fix (or its message, without the explanation every finding of its rule shares), with `[--fix]` on those zanity can fix itself. Without a baseline it assigns only the displayed batch, explicitly says when the display is abbreviated, and provides an exact inspection/export command. With a baseline it separates new findings from inherited backlog and assigns new findings only, or the batch explicitly selected with triage filters or pagination. When the behaviour is already correct, the agent must refactor it so that correctness is explicit enough for the rule to verify, rather than suppressing the finding, disabling its rule or excluding its path. `--limit N` sets how many findings it shows in an automatic agent preview (10 by default, 0 for every one); the rules past them are listed by name and count, to look at with `--rules <name>`. It is on by default when `AI_AGENT` names a coding agent, as agents that follow that convention set it, unless `--json` or `--plain` is given; for an agent that doesn't, set `AI_AGENT` to its name in its environment. An empty value, or `0`, `false`, `no` or `off`, leaves it off.

`--statistics` reports how many findings each rule made, and in how many files, instead of the findings: errors first, then the most frequent, with a total. It shows which rules dominate a codebase before any finding is read, which is where tuning `zanity.toml` starts. `--plain` gives one `rule="…" severity="…" findings=N files=N` line per rule and `--json` an array of the same records. The exit status is the same as for the findings themselves. It can't be combined with `--agent`, `--all`, `--watch` or the baseline and triage options, which choose findings to show.

### Baselines and legacy-code triage

Capture and acceptance are deliberate actions:

```sh
zanity check . --baseline zanity-baseline.json --capture-baseline
zanity check . --baseline zanity-baseline.json --new-only --fail-on warning
zanity check . --baseline zanity-baseline.json --update-baseline
```

Capture records **all** current findings, regardless of display limits or report filters, and refuses to overwrite an existing file. Update first loads and compares the old baseline, reports added, retained and resolved counts, then atomically replaces it with all current findings. Ordinary checks never write it. Commit the baseline if the team wants to share acceptance. Invalid JSON, duplicate/missing identities, incompatible schema/identity versions, missing files and write failures produce explicit nonzero errors; no baseline is silently replaced. Capture and update cannot run with `--watch`.

Comparison labels current findings `new` or `existing`, and returns baseline findings no longer present as `resolved` with their last recorded details. Resolved locations and edits are historical, **not edits to apply**. Baselines never change rule selection or hide existing findings from full reports. Use the same repository working directory, checked paths, rule selection, configuration and inference settings for capture and comparison: changing the analysis scope can make findings appear resolved without fixing them. `--rule` and `--file` below filter reporting only; `--rules` selects which analysis runs.

`--new-only` requires `--baseline` and makes exit status depend only on new findings at `--fail-on` severity. New warnings remain in reports even with the default error-only threshold. Without `--new-only`, existing findings still affect exit status. Without baseline/triage options the existing terminal layout, JSON array, plain records and severity-based exit behavior remain available.

Select bounded batches, grouped by rule and file:

```sh
zanity check . --baseline zanity-baseline.json --triage
zanity check . --baseline zanity-baseline.json --triage --offset 20
zanity check . --baseline zanity-baseline.json --triage --rule long-function --file src/server.py --json > batch.json
```

Triage defaults to 20 findings per page. `--page-size N` accepts 1–10000; `--offset N` skips matching findings. Exact `--rule`, `--file` and `--classification new|existing|resolved|unclassified` filters combine. Ordering is rule, path, line, column, then ID. Unchanged input yields repeatable pages without gaps or duplicates. Reports state the matching total and continuation offset; human and agent reports include a shell-quoted command preserving the scan and filters. Explicit agent batches show the whole selected page. `--limit` affects automatic agent previews only. Unrestricted machine output is complete; neither the agent preview limit nor baselines silently truncate it.

Each machine finding has a 64-character SHA-256 `id`. Identity version 1 hashes length-delimited reported path, rule and source line with surrounding whitespace trimmed, plus the occurrence ordinal among identical anchors in source order. Line numbers, columns, messages, severities and fixes are excluded. Unrelated inserted lines and changes to diagnostic wording preserve IDs; changing the anchor text produces a resolved/new pair. Moving unchanged code within the same file preserves identity, unless it reorders identical anchors. Renaming a containing function preserves unchanged finding anchors. Renaming/moving a file changes its path and therefore all its IDs. Paths use their reported spelling, so use consistent path arguments across runs. Identical anchors have distinct, repeatable IDs, but inserting/deleting/reordering indistinguishable copies can reassign their ordinals. Code changes outside the anchor can retain an ID if the same rule still reports at that anchor; identities are not semantic equivalence proofs.

With baseline or triage/report filters, `--json` returns a versioned object:

```json
{
  "schema_version": 1,
  "identity_version": 1,
  "summary": {"new": 2, "existing": 10000, "resolved": 0},
  "resolved_since_previous": [],
  "pagination": {"matching_total": 10002, "returned": 10002, "offset": 0, "next_offset": null, "next_command": null},
  "findings": []
}
```

`findings` contains the returned full records: ID, classification, rule, severity, message, fix advice, path, one-based line/column and optional byte edits. The empty array above is schematic. Summary counts describe the full comparison before report filters; pagination counts describe the matching selection, including resolved records. Without a baseline findings are `unclassified`. A baseline file separately carries `schema_version`, `identity_version` and the complete `findings` snapshot. Consumers such as Overwatch can use IDs and classifications directly, without parsing prose.

`--watch` applies the same baseline comparison on every save and keeps the baseline unchanged. Its automatic agent report assigns only new findings, never the inherited backlog. Watch reporting also lists the IDs of previously new findings that disappeared since the preceding check in `resolved_since_previous`; baseline-relative `resolved` remains a separate count. Zanity reports diagnostics and transitions only; agent sessions and Stop enforcement remain in Overwatch.


### Deterministic cache

Every language rule caches each source file's local findings and the facts needed by project-wide rules in `~/.cache/zanity/zanity.db`, or the file named by `ZANITY_STORE`. An unchanged file is not parsed again; recursion, naming, vocabulary, dead-symbol and the other cross-file rules are still recomputed from the cached facts together with facts from changed files. The key includes the source, path, language queries, selected rules and whether `--infer` needs function bodies, so changing any of them runs the checker again. An unavailable cache never stops a check.

The `source_analyses` table keeps one row per path and analysis context, replacing it when that source changes. An analysis context is this zanity, the language and the rules, and `analysis_contexts` records when each was last used: the store keeps the 16 most recent and deletes the rows of the rest, so an old zanity's rows go once newer ones have been used. The `result` column is JSON rather than an opaque blob, so agents and people can inspect the exact findings and facts zanity reused. Agent output says when rows were reused and names the database. For example:

```sh
sqlite3 ~/.cache/zanity/zanity.db "
  SELECT path, language, created_at,
         json_array_length(result, '$.findings') AS findings,
         json_array_length(result, '$.functions') AS functions
  FROM source_analyses
  ORDER BY created_at DESC, path
  LIMIT 20;"
```

A check that finds nothing changed skips even that. The `run_analyses` table keeps, for each folder, set of paths and rules checked, the state of every file the last check read, and the chunks of that check's findings, which `run_chunks` keeps as JSON: one chunk per file's findings, named by its digest and shared between runs, so a check after an edit writes only the chunks that changed. When this zanity, `zanity.toml` and every file's contents are as they were, the check reports those findings without recomputing anything. With `--infer` or `--semantic` it also keeps the functions and definitions they read, so they run from the answers already in the store. `--fix` always checks, since it needs every file's facts.

### In an editor with `zanity lsp`

`zanity lsp` is a language server on stdin and stdout. It checks the workspace when the editor connects and again on every save, and shows each finding as a diagnostic, with its fix under the message. Its code actions are:

- **zanity: fix &lt;rule&gt;**, the edit `--fix` would make, for each finding zanity can fix;
- **zanity: fix all N in this file**, every such edit in the file at once (kind `source.fixAll.zanity`, so an editor can run it on save);
- **zanity: flag &lt;rule&gt; here as a false positive**, for any deterministic finding that is wrong.

`zanity lsp --infer` also asks the model on every check, as `zanity check --infer` does; its answers are cached, so after the first check only edited code is asked. A finding the model made offers **zanity: &lt;rule&gt; is not a problem here**, which hides it and stops it being reported for that function, and **zanity: confirm &lt;rule&gt; here**, the same marks `zanity mark` makes.

`zanity lsp --production` runs every rule on every check, as `zanity check --production` does, so the editor shows what a `--production` CI job would fail on.

A flag hides the finding for the rest of the session and keeps it, with the line of code it was about and the zanity version, in the `false_positives` table of `~/.cache/zanity/zanity.db`, so the rule can be made more precise:

```sh
sqlite3 ~/.cache/zanity/zanity.db "SELECT rule, path, line, code, message FROM false_positives ORDER BY flagged_at DESC"
```

A file edited since the last check offers no actions until it is saved, since its findings may have moved. In Neovim:

```lua
vim.lsp.config("zanity", { cmd = { "zanity", "lsp" }, root_markers = { "zanity.toml", ".git" }, filetypes = { "python", "zig", "go", "rust", "java", "cs", "swift", "lua", "javascript", "typescript" } })
vim.lsp.enable("zanity")
```

**Telemetry.** Set `OTEL_EXPORTER_OTLP_ENDPOINT` and the server sends a trace span for each check (findings, fixable, hidden by a flag, files), each fix applied and each false positive flagged (rule, message, path, line and the line of code) as OTLP/HTTP JSON to `<endpoint>/v1/traces`, or to `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` as given. `OTEL_EXPORTER_OTLP_HEADERS` adds headers as `name=value` pairs, such as `Authorization=<write token>` for Logfire at `https://logfire-us.pydantic.dev`; `OTEL_SDK_DISABLED=true` turns it off. Nothing is sent without an endpoint, and a collector that can't be reached costs one warning, then telemetry is off for the session.

### Judging what structure can't settle with `--infer`

Whether an error message is vague, cryptic or unhelpful can often be decided from the code: a message that shows none of the values its condition reads is vague. zanity checks that deterministically on every run. What code structure can't settle, such as whether a message describes a different failure from the one that happened, `--infer` asks of a decision model through the [System One API](https://docs.typesafe.ai/api), after every deterministic check has run. By default that is TypeSafe's hosted Jev:

```sh
export TYPESAFE_API_KEY=...   # from your TypeSafe account
zanity check . --infer
```

Any other System One server works too, such as [Kev](https://github.com/jaredpalmer/kev) running on your own machine, so no code leaves it. Point `[infer]` in `zanity.toml` at it:

```toml
[infer]
url = "http://127.0.0.1:8009"   # default: TYPESAFE_BASE_URL, then https://api.typesafe.ai
model = "kev-latest"            # default: TYPESAFE_DEFAULT_MODEL, then jev-latest
api_key_env = "KEV_API_KEY"     # default: TYPESAFE_API_KEY
```

Only TypeSafe's own API needs a key. For any other server the key is optional, and zanity reads it only from the variable `api_key_env` names, so your TypeSafe key is never sent anywhere else. Answers are stored per model and server, so switching between them never mixes their answers.

| Rule | Asks whether a function |
|---|---|
| `vague-error` | has an error message too vague to find the problem: it doesn't name the input or value that failed, or what was expected |
| `cryptic-error` | has an error message that isn't in plain language: a code, an internal name or jargon |
| `unconstructive-error` | has an error message that says what failed but not what to do about it |
| `misleading-error` | has an error message that describes a different failure from the one that happened (*production*; `--production` includes it) |

Every function is also asked:

| Rule | Asks whether a function |
|---|---|
| `name-behaviour-mismatch` | is named for something different from what its body does |
| `comment-drift` | has a docstring or comment describing behaviour the code doesn't have |
| `query-with-side-effect` | is named like a query (get, is, has, find) but also changes state |
| `partial-failure` | makes several writes where a failure partway leaves data half updated |
| `check-then-act` | checks shared state and then acts on it, though it can change in between |
| `non-idempotent-retry` | retries an operation that isn't safe to repeat |
| `unit-mismatch` | combines quantities in different units without converting |
| `boundary-error` | has a range limit or comparison that looks wrong for its intent |
| `missing-authorisation` | acts for a caller without checking the caller may |
| `mixed-abstraction` | mixes high-level steps with low-level detail such as parsing or raw SQL |

Slow tests are measured from a test runner's JUnit XML report, without inference:

```sh
pytest --junitxml=test-results.xml
zanity check . --junit test-results.xml --slow-test-ms 1000
```

`slow-test` reports each measured test exceeding the threshold (default 1000 ms), at its line in the report. Missing durations and skipped tests are excluded. Reports describe that run; regenerate them after changing tests. Zanity does not execute tests itself. `constant-test-assertion` deterministically flags assertions containing only constants and operators; broader judgments about test value remain inference questions.

And every test case:

| Rule | Asks whether a test | Not asked where this already reported |
|---|---|---|
| `order-dependent-test` | depends on which tests ran before it | `shared-state-in-test`, `filesystem-in-test`, `database-in-test`, `unmanaged-temp-in-test` |
| `combinatorial-test` | varies several independent things at once | |
| `flaky-test` | can pass or fail with no code change | `nondeterministic-test`, `sleep-in-test`, `network-in-test`, `polling-loop` |
| `heavy-setup-test` | needs a lot of setup for what it checks | |
| `unreadable-test` | doesn't let a reader tell what it checks or why | `vague-test-name` |
| `hollow-test` | would still pass if the behaviour it names were broken | |
| `implementation-coupled-test` | would fail after a refactor that keeps behaviour | `call-verification`, `storage-read-in-test` |
| `manual-test` | needs a person to run or judge it | `stdin-in-test`, `debug-leftover` |
| `unfocused-test` | wouldn't say why it failed | `eager-test` |
| `self-mocking-test` | mocks the behaviour it claims to check | |
| `trivial-test` | checks something trivial or only the easy path | `constant-test-assertion` |

And each non-test function in a test file, including fixtures, setup and teardown hooks, and shared helpers:

| Rule | Asks whether test support code |
|---|---|
| `fixture-leaks-state` | changes shared state without restoring it, so tests can affect each other |
| `fixture-hides-behaviour` | replaces the behaviour its tests appear to check |

Each cluster of three or more functions, or three or more tests, with the same structure is asked once:

| Rule | Asks whether the cluster |
|---|---|
| `repeated-mechanics` | repeats the same mechanics, where a small domain language (a builder, a helper named in the domain's words, a table of cases) would say them more readably |

Its fix names the members and what varies between them, which is what that builder or table would take.

And for each family of the [engineering error catalogue](https://github.com/benomahony/zanity/tree/main/catalogue) that no deterministic rule detects, 325 in all, from CWE weaknesses such as `cwe-22` (a path built from input that can escape its directory) to engineering ones such as `ext-distributed-001` (a side effect a retry repeats), one question about each function, each whole file, or the project's build and CI files. Each is a rule named for its family, listed on the [rules page](https://benomahony.github.io/zanity/rules/#catalogue-questions); select or disable them by name like any rule. Families a rule already detects are never asked about, and families only C, C++, PHP or Perl can have are left out. They add hundreds of questions to each function the first time it is seen, so the first run costs more; after that only edited code is asked again.

A finding is reported when the model is at least 80% sure, and says how sure it was. `threshold` under `[infer]` in `zanity.toml` changes that: `threshold = 0.9` reports only what it is at least 90% sure of, and a lower value reports more.

**What is sent**, to the server you chose: the source of each function, fixture or test, each source file for the catalogue's file questions, the first three bodies of each cluster, and only the questions that apply to it and that no deterministic check already answered there: the error-message questions only about functions that raise, return or log an error, and the fixture questions only about non-test functions in test files. Nothing else leaves your machine, and without `--infer` nothing does at all.

**Cost and speed:** answers are cached in a SQLite file, `~/.cache/zanity/zanity.db` (or wherever `ZANITY_STORE` points), keyed by the function's source, so unchanged code is never asked about twice and a second run is instant. A progress line shows how many functions are answered and how long the rest will take. `[infer] concurrency` in `zanity.toml` sets how many requests run at once (default 8, up to 64).

**Calibrating the questions:** `zanity mark app.py:12 cwe-15 --not-a-problem` says a finding is wrong for that function, so it is never reported there again, and `--confirm` says it is real. `zanity review cwe-15` lists unlabelled answers to mark, spread evenly from unsure to sure, so the labels cover what the model missed as well as what it found. `zanity stats` shows how often each question fires and how many of its answers are unsure (between 0.35 and 0.65; a well-posed question has few), and `zanity stats --thresholds` measures each marked question's precision and recall at a range of thresholds, to pick a `threshold` for it under `[questions."<name>"]`.

**Querying what the model said:** each run also keeps every answer in the store, including the ones below the threshold, in `observations` (one row per question, function and place, with the probability, the threshold and whether it fired) and a row in `runs` with the tokens it used. Any SQLite client can read them; with [DuckDB](https://duckdb.org):

```sh
duckdb -c "ATTACH '~/.cache/zanity/zanity.db' AS z (TYPE sqlite, READ_ONLY);
  SELECT rule, count(*) AS asked, sum(fired) AS fired, round(avg(probability), 2) AS mean
  FROM z.observations GROUP BY rule ORDER BY fired DESC"
```

### Comparing meanings with `--semantic`

Some problems are about meaning rather than structure: two names for one idea that share no word, a name that reads like another bounded context's vocabulary, two functions in different files doing one job in different code, or a function whose name, docstring and body tell different stories. `--semantic` finds these by embedding every name, docstring and function body with the configured embedding server, then comparing the vectors. The default server is on your own machine. If you configure a remote server, it receives names, docstrings, and source excerpts over HTTPS. Plain HTTP is only accepted for loopback addresses. No model judges anything: each rule is a cosine against a threshold.

Any server with an OpenAI-compatible `POST /v1/embeddings` works: llama.cpp's `llama-server --embedding`, LM Studio, or Hugging Face's Text Embeddings Inference. The default is `llama-server` on its own default address with [EmbeddingGemma 2](https://ai.google.dev/gemma/docs/embeddinggemma/model_card_2), which leads the open models under 1B parameters on MTEB's code to code retrieval:

```sh
llama-server --embedding -m embeddinggemma-2.gguf   # serves http://127.0.0.1:8080
zanity check . --semantic
```

Point `[semantic]` in `zanity.toml` at another server or model:

```toml
[semantic]
url = "http://127.0.0.1:1234"       # default: http://127.0.0.1:8080
model = "google/embeddinggemma-2"   # default: google/embeddinggemma-2
api_key_env = "EMBED_API_KEY"       # default: none; the key is read only from this variable
```

Each text uses EmbeddingGemma's prompts: a name is embedded as its words, `fetchOrderTotal` as `task: sentence similarity | query: fetch order total`, a docstring or the comment above a function the same way, and a body as a document, `title: <path> | text: <code>`, cut to its first 1500 bytes, with `<|` written as `< |` so code can't name one of the model's special tokens. Functions and methods get all three; classes and variables get a name.

| Rule | Severity | Reports | `[semantic]` setting (default) |
|---|---|---|---|
| `near-synonym` | warning | names whose vectors cluster together across the codebase but share no word, such as `fetch_order` and `retrieve_purchase`; words count as the same when they are equal, share their first five letters, or one is the other with an ending such as `s`, `ed` or `ing` dropped, so `Definition` and `definitions`, `id` and `ids`, and `Reading` and `reads` don't | the cluster's mean cosine (0.95) |
| `context-outlier` | information | a name nearer the centroid of another `[contexts.*]` or `[domains.*]` than its own; names in none count as one context, `global` | how much nearer (0.05) |
| `semantic-coupling` | information | a function whose body is closest to one in another file or context; not tests, functions under six lines, functions `structural-twins` already reported, a function and one it calls (a wrapper reads like what it wraps), or two that already share a helper no other function calls | the cosine (0.92) |
| `intent-mismatch` | warning | a function whose name, docstring and body disagree: the one furthest from the other two, said by name, when it is further from them than they are from each other, and quotes the docstring's first sentence in the fix; not functions a framework, runner or the operating system calls by a fixed name, such as `main` or `setUp`, whose name says nothing to agree with | the margin (0.15) |
| `term-meaning` | information | a documented function whose name uses a word `[vocabulary.terms.<word>]` describes, such as `dismissDiagnostic` for `diagnostic`, but whose docstring reads nearer another described word's description than its own, naming that word; a plural counts as the word, and two described words are needed to compare | how much nearer (0.05) |

The first two port [dddlint](https://github.com/benomahony/dddlint)'s embedding insights. `intent-mismatch` and `semantic-coupling` are cheap, deterministic first passes at what `name-behaviour-mismatch`, `comment-drift` and `structural-twins` look for. EmbeddingGemma 2 puts short names close together: on zanity's own source, half of all pairs of unrelated names score above 0.81, and clustering at 0.85 joined all 1830 names into one cluster, so `near-synonym` starts at 0.95, far above dddlint's 0.6 for MiniLM. The default thresholds are a starting point, not a measurement: every score is kept in `observations`, below the threshold as well, so `zanity mark`, `zanity review` and `zanity stats --thresholds` calibrate these rules as they do the `--infer` questions.

**Search:** `zanity search "<query>"` embeds the query with `task: code retrieval | query: ` and lists the closest functions as `path:line:col: text`, which grep, Vim's quickfix list (`vim -q <(zanity search parse config)`) and VS Code's terminal all read. `--names` and `--docs` match names (of functions, classes and variables) or docstrings instead of bodies, with the similarity prompt; `--limit` sets how many (default 20); `--json` gives each match's path, line, column, last line, text and score. It reuses the vectors `check --semantic` kept, embedding only code that changed since.

**Cost and speed:** vectors are kept in the same SQLite store as `--infer`'s answers, as float16 in `embeddings`, keyed by model, kind (`name`, `doc` or `body`) and the text embedded, so unchanged code is never embedded twice. Vectors are stored per model and server, as `--infer`'s answers are. Requests carry `[semantic] batch` texts each (default 32, up to 256), `[semantic] concurrency` at once (default 4, up to 64).

## Configuration

zanity reads the nearest `zanity.toml` at or above the directory it runs in, stopping at the repository root. For completion, hover docs and errors as you type, make this its first line; editors with a TOML language server, such as VS Code's Even Better TOML, pick it up:

```toml
#:schema https://raw.githubusercontent.com/benomahony/zanity/main/zanity.schema.json
```

Everything is optional:

```toml
# Paths to skip, in .gitignore syntax, relative to this file.
exclude = ["vendor/", "tests/fixtures/**"]

[infer]
# Ask the model on every check, as if run with --infer (default: false).
enabled = true
# The System One server to ask, such as a local Kev (default: TypeSafe's API).
url = "http://127.0.0.1:8009"
# The model to ask (default: jev-latest).
model = "kev-latest"
# The variable holding the API key (default: TYPESAFE_API_KEY); optional except for TypeSafe.
api_key_env = "KEV_API_KEY"
# Requests sent to the model at once (1 to 64, default 8).
concurrency = 16
# How sure the model must be for a judgement to become a finding (above 0 up to 1, default 0.8).
threshold = 0.9

[semantic]
# Embed on every check, as if run with --semantic (default: false).
enabled = true
# The OpenAI-compatible embeddings server (default: http://127.0.0.1:8080, llama-server's own).
url = "http://127.0.0.1:8080"
# The model to ask (default: google/embeddinggemma-2).
model = "google/embeddinggemma-2"
# Texts in one request (1 to 256, default 32) and requests at once (1 to 64, default 4).
batch = 32
concurrency = 4
# The score at which each embedding rule reports, above 0 up to 1.
near-synonym = 0.95
context-outlier = 0.05
semantic-coupling = 0.92
intent-mismatch = 0.15
term-meaning = 0.05

# A question of your own for --infer: a table named for its rule, with the question, what a
# finding says and how to fix it. severity (default "warning"), asks (default "function"; or
# "errors", "fixture", "test", "file" or "project") and threshold are optional.
[questions."payment-without-key"]
question = "Does the function charge a card without an idempotency key?"
finding = "A card is charged without an idempotency key"
fix = "Pass the order's id as the payment's idempotency key."
severity = "error"

# Naming one of zanity's questions retunes it instead: give only what changes.
[questions."cwe-15"]
threshold = 0.95

# Rules that don't report in some files. The pattern is .gitignore syntax, relative to this
# file; add a section per pattern.
[paths."tests/e2e/"]
disable = ["process-in-test", "network-in-test"]

# The project's words for things: names using a banned word, or an alias of the word the
# project settled on, are reported, with the name respelled.
[vocabulary]
forbidden = ["util", "manager"]
# Words that give a name a direction, so us_to_uk and uk_to_us aren't name drift.
directional = ["to", "from"]

[vocabulary.synonyms]
customer = ["client", "user"]

# A word the project describes: what it means, the aliases it replaces, and the type that carries
# it; types named for the word, such as OrderLine, count as its own too. term-without-type reports
# functions named for the word that use none of its types, term-doc-mismatch reports the type when
# its docstring says something else, and with --semantic, term-meaning reports documented
# functions that use the word in another sense.
[vocabulary.terms.order]
description = "A customer's request to buy, from checkout until it is delivered or cancelled."
synonyms = ["purchase"]
type = "Order"

# Parts of the code with words of their own: [domains.<name>] and [contexts.<name>] take
# include (.gitignore patterns), forbidden and a synonyms table. A context applies after a
# domain, and the same name may be defined once in each context. A context's exports are the
# files other contexts may import from it; context-leak reports imports of the rest.
[contexts.billing]
include = ["src/billing/**"]
exports = ["src/billing/__init__.py"]
forbidden = ["discount"]

[contexts.billing.synonyms]
invoice = ["bill", "statement"]

[rules]
# Run only these rules; "all" is every rule, as --production runs. Leave it out to run the
# defaults.
select = ["recursion", "unbounded-loop", "long-function"]
# Rules to switch off, from the selection or the defaults.
disable = ["duplicate-name"]
```

`--rules` on the command line overrides `[rules]`. Files written before the `[rules]` table, with `rules` and `disable` at the top, still work. A mistake in the file stops the run with exit code 2 and names the line and what to write instead, for example `zanity.toml:1: 'recursions' isn't a rule; ...`.

## Suppressing a finding

A comment on the line of the finding silences it, in any language:

```python
value = eval(text)  # zanity: ignore[forbidden-call]
```

`zanity: ignore` with no list silences every rule on that line. A rule can be named by its name or by its code, such as `NASA01-A`.

## Languages

| Language | Extensions |
|---|---|
| Python | `.py` `.pyi` |
| Zig | `.zig` |
| Go | `.go` |
| TypeScript | `.ts` `.mts` `.cts` |
| JavaScript | `.js` `.mjs` `.cjs` `.jsx` |
| Rust | `.rs` |
| Java | `.java` |
| C# | `.cs` `.csx` |
| Swift | `.swift` |
| Lua | `.lua` |

Every rule runs on every language where it means something; `dynamic-allocation`, for example, only applies where memory is managed by hand.

## Rules

<!-- Generated from the Rule definitions by docs/sync.py; edit the code, not this section. -->

All 530 built-in rules are described below. The [rule reference](https://benomahony.github.io/zanity/rules/) also includes each rule's fix, selection tier, aliases and inference question. [Coverage by language](https://benomahony.github.io/zanity/coverage/) shows which rules are tested, unsupported or not applicable.

<details>
<summary>Core rules (205)</summary>

| Rule | Severity | Description |
|---|---|---|
| [`allocation-in-loop`](https://benomahony.github.io/zanity/rules/#allocation-in-loop) | warning | An allocation occurs inside a loop, adding allocation work on every iteration. |
| [`assertion-density`](https://benomahony.github.io/zanity/rules/#assertion-density) | error | A function has fewer meaningful assertions than the configured minimum; assertions that cannot fail do not count. |
| [`assertion-message`](https://benomahony.github.io/zanity/rules/#assertion-message) | warning | An assertion has no message explaining what must hold and why a failure matters. |
| [`assertion-side-effect`](https://benomahony.github.io/zanity/rules/#assertion-side-effect) | error | An assertion changes the state it checks, so disabling assertions would change the program's behaviour. |
| [`assignment-in-condition`](https://benomahony.github.io/zanity/rules/#assignment-in-condition) | warning | An assignment occurs inside a condition, where it can be mistaken for a comparison. |
| [`authentication-lockout-disabled`](https://benomahony.github.io/zanity/rules/#authentication-lockout-disabled) | error | Configuration disables throttling or lockout for repeated authentication attempts. |
| [`boundary-error`](https://benomahony.github.io/zanity/rules/#boundary-error) | error | A function has a range limit or comparison that looks wrong for what it is trying to do. |
| [`branching-double`](https://benomahony.github.io/zanity/rules/#branching-double) | warning | A test double branches on its arguments to choose its response, reimplementing the behaviour it replaces. |
| [`broad-expected-error`](https://benomahony.github.io/zanity/rules/#broad-expected-error) | warning | A test accepts any error, so an unexpected failure can make it pass. |
| [`call-verification`](https://benomahony.github.io/zanity/rules/#call-verification) | warning | A test checks which calls were made instead of the resulting behaviour or state. |
| [`check-then-act`](https://benomahony.github.io/zanity/rules/#check-then-act) | warning | A function checks shared state and then acts on it, though it can change in between. |
| [`class-name-comparison`](https://benomahony.github.io/zanity/rules/#class-name-comparison) | error | Code compares type names instead of the types themselves, allowing collisions across namespaces or class loaders. |
| [`cleartext-credential-url`](https://benomahony.github.io/zanity/rules/#cleartext-credential-url) | error | A URL carrying credentials uses an unencrypted connection. |
| [`cleartext-http`](https://benomahony.github.io/zanity/rules/#cleartext-http) | error | A non-loopback endpoint uses unencrypted HTTP. |
| [`combinatorial-test`](https://benomahony.github.io/zanity/rules/#combinatorial-test) | information | A test varies several independent things at once, so they cannot be checked separately. |
| [`comment-drift`](https://benomahony.github.io/zanity/rules/#comment-drift) | warning | A function has a docstring or comment describing behaviour the code does not implement. |
| [`complex-function`](https://benomahony.github.io/zanity/rules/#complex-function) | warning | A function contains more decision points than the configured complexity limit. |
| [`constant-aead-nonce`](https://benomahony.github.io/zanity/rules/#constant-aead-nonce) | error | Authenticated encryption uses a fixed nonce that can repeat under the same key. |
| [`constant-assertion`](https://benomahony.github.io/zanity/rules/#constant-assertion) | error | An assertion checks a value already fixed by the code, so it cannot reveal a defect. |
| [`constant-cbc-iv`](https://benomahony.github.io/zanity/rules/#constant-cbc-iv) | error | CBC encryption uses a fixed initialization vector that can repeat under the same key. |
| [`constant-condition`](https://benomahony.github.io/zanity/rules/#constant-condition) | warning | A condition has a constant value, so the same branch always runs. |
| [`constant-password-salt`](https://benomahony.github.io/zanity/rules/#constant-password-salt) | error | Password derivation uses a fixed salt rather than a distinct random salt for each password. |
| [`constant-random-seed`](https://benomahony.github.io/zanity/rules/#constant-random-seed) | error | Production code initializes a random generator with a fixed seed, making its output predictable. |
| [`constant-test-assertion`](https://benomahony.github.io/zanity/rules/#constant-test-assertion) | warning | A test assertion's result is fixed by literals, types or local assignments rather than the code under test. |
| [`context-leak`](https://benomahony.github.io/zanity/rules/#context-leak) | warning | A file imports another bounded context's private implementation instead of its declared exports. |
| [`context-outlier`](https://benomahony.github.io/zanity/rules/#context-outlier) | information | With --semantic, a name is closer to another bounded context's vocabulary than to its own. |
| [`conversion-assertion`](https://benomahony.github.io/zanity/rules/#conversion-assertion) | information | An assertion restates the result type or property guaranteed by an explicit conversion. |
| [`cookie-httponly-disabled`](https://benomahony.github.io/zanity/rules/#cookie-httponly-disabled) | error | Configuration disables the HttpOnly attribute on a sensitive cookie, exposing it to scripts. |
| [`cookie-samesite-disabled`](https://benomahony.github.io/zanity/rules/#cookie-samesite-disabled) | error | Configuration disables SameSite protection on sensitive cookies. |
| [`cookie-secure-disabled`](https://benomahony.github.io/zanity/rules/#cookie-secure-disabled) | error | Configuration disables the Secure attribute on a sensitive cookie, allowing it over an unencrypted connection. |
| [`cryptic-error`](https://benomahony.github.io/zanity/rules/#cryptic-error) | warning | A function has an error message that isn't in plain language: a code, an internal name or jargon. |
| [`csrf-protection-disabled`](https://benomahony.github.io/zanity/rules/#csrf-protection-disabled) | error | Configuration disables the framework's protection against cross-site request forgery. |
| [`cyclic-import`](https://benomahony.github.io/zanity/rules/#cyclic-import) | warning | Files form an import cycle, leaving each module dependent on another in the cycle. |
| [`database-in-test`](https://benomahony.github.io/zanity/rules/#database-in-test) | warning | A test connects to a real database rather than an in-memory database. |
| [`dead-parameter`](https://benomahony.github.io/zanity/rules/#dead-parameter) | warning | A function declares a parameter that its body never reads, unless the signature requires it or its name marks it unused. |
| [`dead-symbol`](https://benomahony.github.io/zanity/rules/#dead-symbol) | warning | A definition has no visible use or recognized external entry point in the checked code. |
| [`debug-leftover`](https://benomahony.github.io/zanity/rules/#debug-leftover) | error | A debugging statement or call remains in code that may ship, stopping execution or exposing program state. |
| [`deep-nesting`](https://benomahony.github.io/zanity/rules/#deep-nesting) | warning | Control flow is nested beyond the configured depth limit. |
| [`default-credential`](https://benomahony.github.io/zanity/rules/#default-credential) | error | Configuration supplies a reusable default credential instead of requiring a unique one. |
| [`default-password`](https://benomahony.github.io/zanity/rules/#default-password) | error | Configuration supplies a reusable default password instead of requiring a unique one. |
| [`direct-thread`](https://benomahony.github.io/zanity/rules/#direct-thread) | warning | Code creates a thread directly instead of using the application's managed executor. |
| [`directory-listing-enabled`](https://benomahony.github.io/zanity/rules/#directory-listing-enabled) | error | A server configuration enables directory indexes, exposing files that were not explicitly routed. |
| [`discarded-comparison`](https://benomahony.github.io/zanity/rules/#discarded-comparison) | error | A comparison's result is discarded where an assignment or a check may have been intended. |
| [`discarded-span-context`](https://benomahony.github.io/zanity/rules/#discarded-span-context) | warning | Code starts a span and discards its returned context, preventing later work from inheriting that span. |
| [`divide-by-zero`](https://benomahony.github.io/zanity/rules/#divide-by-zero) | error | An arithmetic expression divides by literal zero. |
| [`download-execution`](https://benomahony.github.io/zanity/rules/#download-execution) | error | A script downloads remote content and executes it without verifying the downloaded artifact first. |
| [`duplicate-name`](https://benomahony.github.io/zanity/rules/#duplicate-name) | warning | The same externally usable name is defined more than once in one language and domain or bounded context. |
| [`duplicated-expression`](https://benomahony.github.io/zanity/rules/#duplicated-expression) | warning | A function repeats a nontrivial expression that could be computed once and named. |
| [`dynamic-allocation`](https://benomahony.github.io/zanity/rules/#dynamic-allocation) | error | A function allocates memory outside an initialization function. |
| [`dynamic-span-name`](https://benomahony.github.io/zanity/rules/#dynamic-span-name) | warning | A tracing span's name is constructed from runtime values, creating a separate name for each value. |
| [`eager-test`](https://benomahony.github.io/zanity/rules/#eager-test) | warning | A test exercises too many distinct behaviours instead of checking one outcome. |
| [`empty-block`](https://benomahony.github.io/zanity/rules/#empty-block) | warning | A block has an empty body, suggesting unfinished work or a missing statement. |
| [`empty-synchronized`](https://benomahony.github.io/zanity/rules/#empty-synchronized) | warning | A synchronization block acquires a monitor but contains no operation to protect. |
| [`equals-without-hashcode`](https://benomahony.github.io/zanity/rules/#equals-without-hashcode) | error | A type defines value equality without a corresponding hash code. |
| [`explicit-finalizer`](https://benomahony.github.io/zanity/rules/#explicit-finalizer) | warning | Code calls a finalizer explicitly instead of using an explicit resource-release operation. |
| [`extractable-block`](https://benomahony.github.io/zanity/rules/#extractable-block) | information | A contiguous block inside a function has its own inputs and outputs and could become a named helper. |
| [`field-chain-in-loop`](https://benomahony.github.io/zanity/rules/#field-chain-in-loop) | warning | A loop repeatedly follows nested fields from each element instead of reading adjacent data. |
| [`filesystem-in-test`](https://benomahony.github.io/zanity/rules/#filesystem-in-test) | warning | A test reads or changes real files outside its own isolated temporary directory. |
| [`fixture-hides-behaviour`](https://benomahony.github.io/zanity/rules/#fixture-hides-behaviour) | warning | A test fixture or helper replaces the behaviour its tests appear to check, so they pass without exercising it. |
| [`fixture-leaks-state`](https://benomahony.github.io/zanity/rules/#fixture-leaks-state) | warning | A test fixture or helper changes shared state without restoring it, so tests that use it can affect each other. |
| [`flaky-test`](https://benomahony.github.io/zanity/rules/#flaky-test) | error | A test can pass or fail with no code change, because it depends on time, randomness, the network, timing or ordering. |
| [`float-equality`](https://benomahony.github.io/zanity/rules/#float-equality) | warning | A comparison tests floating-point values for exact equality despite possible rounding differences. |
| [`forbidden-call`](https://benomahony.github.io/zanity/rules/#forbidden-call) | warning | A call uses an API listed as forbidden for the language or project, such as dynamic code evaluation. |
| [`forbidden-term`](https://benomahony.github.io/zanity/rules/#forbidden-term) | warning | An identifier contains a word banned by the project's vocabulary, domain or bounded context. |
| [`generic-catch`](https://benomahony.github.io/zanity/rules/#generic-catch) | warning | An exception handler catches a general exception type, including failures it may not be able to handle. |
| [`generic-throw`](https://benomahony.github.io/zanity/rules/#generic-throw) | warning | Code raises a general exception type, preventing callers from identifying this specific failure by type. |
| [`goto-statement`](https://benomahony.github.io/zanity/rules/#goto-statement) | warning | A jump transfers control to a named label elsewhere in the function. |
| [`guaranteed-length`](https://benomahony.github.io/zanity/rules/#guaranteed-length) | information | A length comparison checks a condition that the value's construction or type already guarantees. |
| [`guarded-assertion`](https://benomahony.github.io/zanity/rules/#guarded-assertion) | warning | An assertion repeats a condition already established by a preceding guard or assertion. |
| [`hardcoded-secret`](https://benomahony.github.io/zanity/rules/#hardcoded-secret) | error | Source code contains a value that looks like an embedded password, token, private key or other secret. |
| [`hashcode-without-equals`](https://benomahony.github.io/zanity/rules/#hashcode-without-equals) | error | A type defines a hash code without corresponding value equality. |
| [`heavy-setup-test`](https://benomahony.github.io/zanity/rules/#heavy-setup-test) | information | A test needs a lot of setup for what it checks, which suggests the code is hard to use. |
| [`hollow-test`](https://benomahony.github.io/zanity/rules/#hollow-test) | error | A test would still pass if the behaviour it names were broken. |
| [`identity-comparison`](https://benomahony.github.io/zanity/rules/#identity-comparison) | error | A comparison uses object identity where equal values may be expected. |
| [`implementation-coupled-test`](https://benomahony.github.io/zanity/rules/#implementation-coupled-test) | warning | A test would fail after a refactor that keeps behaviour the same, because it checks internal details. |
| [`insecure-temp-file`](https://benomahony.github.io/zanity/rules/#insecure-temp-file) | error | Code chooses a temporary filename without atomically creating and opening the file. |
| [`intent-mismatch`](https://benomahony.github.io/zanity/rules/#intent-mismatch) | warning | With --semantic, a function's name, documentation and body disagree about what it does. |
| [`invariant-in-loop`](https://benomahony.github.io/zanity/rules/#invariant-in-loop) | warning | A loop repeatedly computes an expression whose inputs do not change inside the loop. |
| [`legacy-tls-version`](https://benomahony.github.io/zanity/rules/#legacy-tls-version) | error | Configuration permits obsolete SSL or TLS protocol versions. |
| [`long-file`](https://benomahony.github.io/zanity/rules/#long-file) | warning | A source file exceeds the configured limit on lines of code. |
| [`long-function`](https://benomahony.github.io/zanity/rules/#long-function) | warning | A function exceeds the configured limit on lines of code. |
| [`long-parameter-list`](https://benomahony.github.io/zanity/rules/#long-parameter-list) | warning | A function takes more parameters than the configured limit. |
| [`long-test`](https://benomahony.github.io/zanity/rules/#long-test) | warning | A test exceeds the configured limit on lines of code. |
| [`manual-test`](https://benomahony.github.io/zanity/rules/#manual-test) | error | A test needs a person to run or judge it. |
| [`message-chain`](https://benomahony.github.io/zanity/rules/#message-chain) | warning | An expression follows a chain of fields or methods beyond the configured limit. |
| [`misleading-error`](https://benomahony.github.io/zanity/rules/#misleading-error) | warning | A function has an error message that describes a different failure from the one that happened. |
| [`misplaced-test`](https://benomahony.github.io/zanity/rules/#misplaced-test) | warning | A test lives in a different domain or bounded context from its uniquely identified subject. |
| [`missing-authorisation`](https://benomahony.github.io/zanity/rules/#missing-authorisation) | warning | A function performs a privileged or user-specific action without checking the caller may. |
| [`missing-default`](https://benomahony.github.io/zanity/rules/#missing-default) | warning | A switch omits a default case, allowing unmatched values to pass through silently. |
| [`missing-integer-radix`](https://benomahony.github.io/zanity/rules/#missing-integer-radix) | warning | An integer-parsing call omits an explicit radix, leaving the numeric base implicit. |
| [`missing-super-clone`](https://benomahony.github.io/zanity/rules/#missing-super-clone) | warning | A clone method constructs its copy without calling the superclass's clone method. |
| [`missing-super-finalizer`](https://benomahony.github.io/zanity/rules/#missing-super-finalizer) | warning | An overriding finalizer omits the call to its superclass's finalizer. |
| [`mixed-abstraction`](https://benomahony.github.io/zanity/rules/#mixed-abstraction) | information | A function mixes high-level steps with low-level detail such as parsing or raw SQL. |
| [`mutable-artifact-reference`](https://benomahony.github.io/zanity/rules/#mutable-artifact-reference) | warning | A build or deployment refers to an artifact by a mutable tag or branch rather than an immutable digest or commit. |
| [`name-behaviour-mismatch`](https://benomahony.github.io/zanity/rules/#name-behaviour-mismatch) | warning | A function is named for something materially different from what its body does. |
| [`name-drift`](https://benomahony.github.io/zanity/rules/#name-drift) | warning | The same concept is spelled in different word orders or forms instead of using a consistent project name. |
| [`near-synonym`](https://benomahony.github.io/zanity/rules/#near-synonym) | warning | With --semantic, names express the same idea using unrelated words. |
| [`nested-regex-quantifier`](https://benomahony.github.io/zanity/rules/#nested-regex-quantifier) | error | A regular expression nests repeated groups that can cause excessive backtracking. |
| [`network-in-test`](https://benomahony.github.io/zanity/rules/#network-in-test) | warning | A test makes a real network request or connection. |
| [`no-effect-statement`](https://benomahony.github.io/zanity/rules/#no-effect-statement) | warning | A statement evaluates a value and discards it without affecting the program. |
| [`non-canonical-term`](https://benomahony.github.io/zanity/rules/#non-canonical-term) | warning | An identifier uses a synonym where the project vocabulary specifies a canonical word. |
| [`non-idempotent-retry`](https://benomahony.github.io/zanity/rules/#non-idempotent-retry) | error | A function retries an operation that is not safe to repeat, so a retry can apply it twice. |
| [`nondeterministic-test`](https://benomahony.github.io/zanity/rules/#nondeterministic-test) | warning | A test reads randomness or the current time without a controlled source. |
| [`null-catch`](https://benomahony.github.io/zanity/rules/#null-catch) | warning | An exception handler catches a null dereference instead of checking the value before using it. |
| [`obsolete-call`](https://benomahony.github.io/zanity/rules/#obsolete-call) | warning | A call uses an API recognized as obsolete or deprecated. |
| [`opaque-check`](https://benomahony.github.io/zanity/rules/#opaque-check) | warning | A test checks a comparison as a boolean, hiding the compared values when it fails. |
| [`order-dependent-test`](https://benomahony.github.io/zanity/rules/#order-dependent-test) | warning | A test can pass or fail depending on which tests ran before it, because it shares state with them. |
| [`oversized-file`](https://benomahony.github.io/zanity/rules/#oversized-file) | error | A source file exceeds the byte limit the checker can read and analyze. |
| [`padded-struct`](https://benomahony.github.io/zanity/rules/#padded-struct) | warning | A struct's field order introduces padding that a different order would avoid. |
| [`parameter-allocation-size`](https://benomahony.github.io/zanity/rules/#parameter-allocation-size) | warning | A function parameter directly determines an allocation's size. |
| [`parameter-expression-language`](https://benomahony.github.io/zanity/rules/#parameter-expression-language) | warning | A function parameter supplies expression-language code to be evaluated. |
| [`parameter-file-path`](https://benomahony.github.io/zanity/rules/#parameter-file-path) | warning | A function parameter supplies a path to a file-access operation. |
| [`parameter-format-string`](https://benomahony.github.io/zanity/rules/#parameter-format-string) | warning | A function parameter supplies formatting syntax rather than a value inserted into a fixed format string. |
| [`parameter-header-value`](https://benomahony.github.io/zanity/rules/#parameter-header-value) | warning | A function parameter supplies an HTTP header value that could carry line breaks or control characters. |
| [`parameter-ldap-filter`](https://benomahony.github.io/zanity/rules/#parameter-ldap-filter) | warning | A function parameter supplies LDAP filter syntax. |
| [`parameter-log-message`](https://benomahony.github.io/zanity/rules/#parameter-log-message) | warning | A function parameter is used directly as a log message, allowing its text to shape the log entry. |
| [`parameter-network-target`](https://benomahony.github.io/zanity/rules/#parameter-network-target) | warning | A function parameter chooses the destination of a network request. |
| [`parameter-raw-html`](https://benomahony.github.io/zanity/rules/#parameter-raw-html) | error | A function parameter is treated as trusted HTML instead of being escaped as data. |
| [`parameter-redirect-target`](https://benomahony.github.io/zanity/rules/#parameter-redirect-target) | warning | A function parameter chooses a redirect destination. |
| [`parameter-template-source`](https://benomahony.github.io/zanity/rules/#parameter-template-source) | warning | A function parameter supplies executable template source instead of template data. |
| [`parameter-window-opener`](https://benomahony.github.io/zanity/rules/#parameter-window-opener) | warning | A function parameter supplies a newly opened window's destination without isolating the opener. |
| [`parameter-xpath-expression`](https://benomahony.github.io/zanity/rules/#parameter-xpath-expression) | warning | A function parameter supplies XPath expression syntax. |
| [`parse-error`](https://benomahony.github.io/zanity/rules/#parse-error) | warning | A source file contains syntax the parser cannot fully parse; other rules still check the recovered syntax tree. |
| [`partial-failure`](https://benomahony.github.io/zanity/rules/#partial-failure) | warning | A function makes several writes or external calls where a failure partway leaves data half updated. |
| [`passthrough-wrapper`](https://benomahony.github.io/zanity/rules/#passthrough-wrapper) | warning | A function only forwards its arguments to another call without adding behaviour. |
| [`plaintext-config-secret`](https://benomahony.github.io/zanity/rules/#plaintext-config-secret) | error | A project configuration file contains a literal credential instead of a reference to a secret source. |
| [`pointer-collection`](https://benomahony.github.io/zanity/rules/#pointer-collection) | warning | A collection keeps each element behind a pointer or box instead of storing the elements contiguously. |
| [`polling-loop`](https://benomahony.github.io/zanity/rules/#polling-loop) | warning | A test or test helper repeatedly polls a condition with a sleep between attempts. |
| [`precedence-trap`](https://benomahony.github.io/zanity/rules/#precedence-trap) | error | Operators bind in an order that differs from the expression's apparent grouping. |
| [`privileged-container`](https://benomahony.github.io/zanity/rules/#privileged-container) | error | Container configuration grants privileged execution instead of the specific capabilities it needs. |
| [`process-exit`](https://benomahony.github.io/zanity/rules/#process-exit) | warning | Code calls an API that immediately terminates the process instead of returning control to its caller. |
| [`process-in-test`](https://benomahony.github.io/zanity/rules/#process-in-test) | warning | A test starts a real external process. |
| [`prototype-mutation`](https://benomahony.github.io/zanity/rules/#prototype-mutation) | warning | An assignment through \_\_proto\_\_ changes inherited behaviour outside the object's declared properties. |
| [`public-clone-method`](https://benomahony.github.io/zanity/rules/#public-clone-method) | warning | A public clone method remains overridable, allowing subclasses to bypass construction invariants. |
| [`public-finalizer`](https://benomahony.github.io/zanity/rules/#public-finalizer) | warning | A finalizer is public, allowing callers to invoke runtime cleanup directly. |
| [`public-static-array`](https://benomahony.github.io/zanity/rules/#public-static-array) | warning | A public constant exposes an array whose contents remain mutable. |
| [`public-static-field`](https://benomahony.github.io/zanity/rules/#public-static-field) | warning | A public static field can be reassigned, allowing callers to replace shared process state. |
| [`public-storage`](https://benomahony.github.io/zanity/rules/#public-storage) | error | Storage configuration exposes objects publicly instead of restricting access to authorized users. |
| [`quantum-vulnerable-crypto`](https://benomahony.github.io/zanity/rules/#quantum-vulnerable-crypto) | information | A call or algorithm name selects public-key cryptography vulnerable to quantum attacks. |
| [`query-with-side-effect`](https://benomahony.github.io/zanity/rules/#query-with-side-effect) | warning | A function is named like a query but also changes state. |
| [`recursion`](https://benomahony.github.io/zanity/rules/#recursion) | warning | A function calls itself directly or through a cycle of other functions, including across files. |
| [`redundant-null-check`](https://benomahony.github.io/zanity/rules/#redundant-null-check) | warning | A null check repeats a guarantee already established by an earlier use or check of the value. |
| [`relaxed-check`](https://benomahony.github.io/zanity/rules/#relaxed-check) | warning | A setting, annotation or suppression turns off a compiler, test or analysis check or lets its failure pass. |
| [`repeated-mechanics`](https://benomahony.github.io/zanity/rules/#repeated-mechanics) | information | Functions or tests repeat the same mechanics with different names and values, where a shared helper or table of cases could express the differences. |
| [`restated-type`](https://benomahony.github.io/zanity/rules/#restated-type) | warning | An assertion checks a type property already guaranteed by the parameter's declared type. |
| [`return-in-finally`](https://benomahony.github.io/zanity/rules/#return-in-finally) | error | A return in a finally block replaces a return or exception already in progress. |
| [`rsa-without-oaep`](https://benomahony.github.io/zanity/rules/#rsa-without-oaep) | error | RSA encryption selects PKCS#1 v1.5 padding instead of OAEP. |
| [`secret-in-log`](https://benomahony.github.io/zanity/rules/#secret-in-log) | error | A logging call includes a value whose name identifies it as a secret. |
| [`self-mocking-test`](https://benomahony.github.io/zanity/rules/#self-mocking-test) | warning | A test mocks the behaviour it claims to check, so it can pass while the real code fails. |
| [`semantic-coupling`](https://benomahony.github.io/zanity/rules/#semantic-coupling) | information | With --semantic, function bodies in different files express the same behaviour in different code. |
| [`sensitive-query-string`](https://benomahony.github.io/zanity/rules/#sensitive-query-string) | error | A URL query string contains a credential or other sensitive value. |
| [`session-expiry-disabled`](https://benomahony.github.io/zanity/rules/#session-expiry-disabled) | error | Configuration disables bounded expiration of authenticated sessions. |
| [`shared-state-in-test`](https://benomahony.github.io/zanity/rules/#shared-state-in-test) | warning | A test changes process-wide state, such as environment variables, the working directory or global defaults. |
| [`shell-command`](https://benomahony.github.io/zanity/rules/#shell-command) | warning | A command line built from runtime values is passed to a shell, allowing those values to introduce commands. |
| [`single-impl-abstraction`](https://benomahony.github.io/zanity/rules/#single-impl-abstraction) | information | An interface or abstraction has only one implementation in the checked code. |
| [`skipped-test`](https://benomahony.github.io/zanity/rules/#skipped-test) | warning | A test is disabled unconditionally, or an expected failure is not required to fail. |
| [`sleep-in-test`](https://benomahony.github.io/zanity/rules/#sleep-in-test) | warning | A test or test helper waits for a fixed amount of real time. |
| [`slow-test`](https://benomahony.github.io/zanity/rules/#slow-test) | warning | A test's measured duration in a supplied test report exceeds the configured time budget. |
| [`sql-built-from-strings`](https://benomahony.github.io/zanity/rules/#sql-built-from-strings) | error | SQL query text is assembled from runtime values instead of passing those values as parameters. |
| [`stdin-in-test`](https://benomahony.github.io/zanity/rules/#stdin-in-test) | warning | A test reads interactive input and can wait indefinitely for a person to answer. |
| [`storage-read-in-test`](https://benomahony.github.io/zanity/rules/#storage-read-in-test) | warning | A test or helper reads storage directly to check an outcome instead of using the code's own interface. |
| [`structural-twins`](https://benomahony.github.io/zanity/rules/#structural-twins) | warning | Functions have the same structure and differ only in names or literal values. |
| [`struts-public-field`](https://benomahony.github.io/zanity/rules/#struts-public-field) | warning | A Struts ActionForm exposes a field outside its accessors and validation. |
| [`suspicious-comment`](https://benomahony.github.io/zanity/rules/#suspicious-comment) | warning | A comment contains a marker for a known defect, incomplete implementation or work left unfinished. |
| [`swallowed-error`](https://benomahony.github.io/zanity/rules/#swallowed-error) | warning | An error handler does nothing, so the failure disappears without being handled or reported. |
| [`switch-fallthrough`](https://benomahony.github.io/zanity/rules/#switch-fallthrough) | warning | A switch case falls through into the next case without an explicit control-flow exit. |
| [`term-doc-mismatch`](https://benomahony.github.io/zanity/rules/#term-doc-mismatch) | warning | A vocabulary term's linked type has documentation that differs from the term's configured description. |
| [`term-meaning`](https://benomahony.github.io/zanity/rules/#term-meaning) | information | With --semantic, a function uses a project vocabulary term in a different sense from its configured meaning. |
| [`term-without-type`](https://benomahony.github.io/zanity/rules/#term-without-type) | warning | A function names a vocabulary term but does not use the type associated with that term where its types are visible. |
| [`test-double`](https://benomahony.github.io/zanity/rules/#test-double) | warning | Test code replaces behaviour with a mock, stub or other test double. |
| [`thread-run`](https://benomahony.github.io/zanity/rules/#thread-run) | error | Code calls run on a newly constructed thread, executing the work in the caller instead of starting the thread. |
| [`tls-verification-disabled`](https://benomahony.github.io/zanity/rules/#tls-verification-disabled) | error | A connection disables TLS certificate verification, allowing server impersonation. |
| [`trivial-test`](https://benomahony.github.io/zanity/rules/#trivial-test) | warning | A test checks something trivial or only the easy path, so passing it says little. |
| [`unawaited-call`](https://benomahony.github.io/zanity/rules/#unawaited-call) | error | An asynchronous call's result is discarded instead of being awaited or retained. |
| [`unbounded-loop`](https://benomahony.github.io/zanity/rules/#unbounded-loop) | warning | A loop has no statically visible bound or exit, so it may run forever. |
| [`unconstructive-error`](https://benomahony.github.io/zanity/rules/#unconstructive-error) | warning | A function has an error message that says what failed but not what to do about it. |
| [`undocumented-test`](https://benomahony.github.io/zanity/rules/#undocumented-test) | warning | A long test has no attached documentation or descriptive sentence explaining the behaviour it checks. |
| [`unended-span`](https://benomahony.github.io/zanity/rules/#unended-span) | warning | A manually started tracing span is neither ended, returned nor stored for another owner to end. |
| [`unfocused-test`](https://benomahony.github.io/zanity/rules/#unfocused-test) | warning | A test would not say why it failed, because it checks several things or one large opaque value. |
| [`ungated-deployment`](https://benomahony.github.io/zanity/rules/#ungated-deployment) | error | A CI job deploys without requiring its tests to have passed. |
| [`ungated-release`](https://benomahony.github.io/zanity/rules/#ungated-release) | error | A CI job publishes a release or package without requiring its tests to have passed. |
| [`unit-mismatch`](https://benomahony.github.io/zanity/rules/#unit-mismatch) | error | A function combines quantities in different units without converting them. |
| [`unmanaged-temp-in-test`](https://benomahony.github.io/zanity/rules/#unmanaged-temp-in-test) | warning | A test creates temporary files or directories that its test framework does not clean up. |
| [`unreachable-code`](https://benomahony.github.io/zanity/rules/#unreachable-code) | warning | A statement follows control flow that always leaves the block, so the statement cannot run. |
| [`unreadable-test`](https://benomahony.github.io/zanity/rules/#unreadable-test) | information | A test does not let a reader tell what behaviour it checks or why. |
| [`unrestricted-framing`](https://benomahony.github.io/zanity/rules/#unrestricted-framing) | error | A framing policy allows unrestricted embedding instead of limiting permitted frame ancestors. |
| [`unsafe-deserialization`](https://benomahony.github.io/zanity/rules/#unsafe-deserialization) | error | Code invokes a deserializer capable of constructing executable objects or running code from its input. |
| [`unsafe-jni`](https://benomahony.github.io/zanity/rules/#unsafe-jni) | warning | A native method declaration crosses a boundary where the managed runtime no longer checks memory or types. |
| [`unscheduled-analysis`](https://benomahony.github.io/zanity/rules/#unscheduled-analysis) | warning | The project files don't run a strict static analyser automatically on every change, or daily, and require it to pass with no warnings. |
| [`untraced-entry-point`](https://benomahony.github.io/zanity/rules/#untraced-entry-point) | warning | A project uses tracing but leaves request handlers without spans or recognized automatic instrumentation. |
| [`untrusted-search-path`](https://benomahony.github.io/zanity/rules/#untrusted-search-path) | error | An executable search path includes the current directory, allowing local files to shadow trusted programs. |
| [`vague-error`](https://benomahony.github.io/zanity/rules/#vague-error) | warning | A function has an error message too vague to find the problem: it doesn't name the input or value that failed, or what was expected. |
| [`vague-test-name`](https://benomahony.github.io/zanity/rules/#vague-test-name) | warning | A test's name does not describe the behaviour it expects. |
| [`variadic-parameter`](https://benomahony.github.io/zanity/rules/#variadic-parameter) | information | A function accepts a variable number of arguments instead of an explicit parameter list. |
| [`vocabulary-conflict`](https://benomahony.github.io/zanity/rules/#vocabulary-conflict) | error | The configured vocabulary contradicts itself, for example by banning a canonical word or assigning a synonym two meanings. |
| [`wall-clock-duration`](https://benomahony.github.io/zanity/rules/#wall-clock-duration) | warning | Code measures elapsed time with a wall clock that can jump instead of a monotonic clock. |
| [`weak-hash`](https://benomahony.github.io/zanity/rules/#weak-hash) | warning | Code uses a hash algorithm recognized as too weak for protecting data. |
| [`weak-password-length`](https://benomahony.github.io/zanity/rules/#weak-password-length) | error | A configured minimum password length is below the rule's required minimum. |
| [`weak-random`](https://benomahony.github.io/zanity/rules/#weak-random) | error | Production code uses a general-purpose random generator that is unsuitable for security decisions. |
| [`weakened-check`](https://benomahony.github.io/zanity/rules/#weakened-check) | warning | A project setting weakens a compiler, linter, type checker, test or coverage check. |
| [`wide-hot-struct`](https://benomahony.github.io/zanity/rules/#wide-hot-struct) | information | A function loops over many structs or objects but uses only one or two of their many fields on each pass. |
| [`wide-scope`](https://benomahony.github.io/zanity/rules/#wide-scope) | warning | A declaration is visible in a broader scope than the code that uses it requires. |
| [`wildcard-cors-origin`](https://benomahony.github.io/zanity/rules/#wildcard-cors-origin) | error | A CORS configuration permits every origin to make cross-origin requests. |
| [`world-writable-permission`](https://benomahony.github.io/zanity/rules/#world-writable-permission) | error | Configuration or a command grants write access to everyone on a deployed file or directory. |
| [`xml-entity-expansion`](https://benomahony.github.io/zanity/rules/#xml-entity-expansion) | error | XML parsing enables external or recursively expanded entities. |

</details>

<details>
<summary>Catalogue questions (325)</summary>

| Rule | Severity | Description |
|---|---|---|
| [`cwe-1007`](https://benomahony.github.io/zanity/rules/#cwe-1007) | information | Look-alike characters can make one identifier pass for another. |
| [`cwe-1024`](https://benomahony.github.io/zanity/rules/#cwe-1024) | warning | Values of different types are compared, which can give wrong results. |
| [`cwe-1025`](https://benomahony.github.io/zanity/rules/#cwe-1025) | warning | The comparison looks at the wrong properties. |
| [`cwe-1037`](https://benomahony.github.io/zanity/rules/#cwe-1037) | information | Speculative execution can bypass this security check. |
| [`cwe-1042`](https://benomahony.github.io/zanity/rules/#cwe-1042) | warning | A mutable static member makes every instance share state. |
| [`cwe-1043`](https://benomahony.github.io/zanity/rules/#cwe-1043) | information | A data structure here has too many non-primitive fields. |
| [`cwe-1044`](https://benomahony.github.io/zanity/rules/#cwe-1044) | information | This function spans an unusual number of architectural layers. |
| [`cwe-1046`](https://benomahony.github.io/zanity/rules/#cwe-1046) | information | Concatenating strings in a loop copies them each time. |
| [`cwe-1048`](https://benomahony.github.io/zanity/rules/#cwe-1048) | information | This function depends on too many outside functions. |
| [`cwe-1049`](https://benomahony.github.io/zanity/rules/#cwe-1049) | information | This query has many joins or subqueries on large tables. |
| [`cwe-1050`](https://benomahony.github.io/zanity/rules/#cwe-1050) | warning | Platform resources are acquired in a loop. |
| [`cwe-1051`](https://benomahony.github.io/zanity/rules/#cwe-1051) | warning | Network locations are hard coded. |
| [`cwe-1052`](https://benomahony.github.io/zanity/rules/#cwe-1052) | information | Data is initialised with an unnamed literal that is likely to change or is repeated. |
| [`cwe-1053`](https://benomahony.github.io/zanity/rules/#cwe-1053) | information | This module does not document its design. |
| [`cwe-1054`](https://benomahony.github.io/zanity/rules/#cwe-1054) | information | This skips a layer by calling a deeper layer directly. |
| [`cwe-1055`](https://benomahony.github.io/zanity/rules/#cwe-1055) | information | A class inherits from more than one concrete class. |
| [`cwe-1057`](https://benomahony.github.io/zanity/rules/#cwe-1057) | warning | This bypasses the project's data access layer. |
| [`cwe-1058`](https://benomahony.github.io/zanity/rules/#cwe-1058) | error | Shared mutable static state is modified from multiple threads. |
| [`cwe-1060`](https://benomahony.github.io/zanity/rules/#cwe-1060) | information | This makes many separate data queries. |
| [`cwe-1062`](https://benomahony.github.io/zanity/rules/#cwe-1062) | warning | A parent class depends on its child class. |
| [`cwe-1063`](https://benomahony.github.io/zanity/rules/#cwe-1063) | information | Instances are created in a static block or at import time. |
| [`cwe-1065`](https://benomahony.github.io/zanity/rules/#cwe-1065) | warning | Resources are managed directly instead of through the application server. |
| [`cwe-1066`](https://benomahony.github.io/zanity/rules/#cwe-1066) | information | A serialisable class has no serialisation control. |
| [`cwe-1067`](https://benomahony.github.io/zanity/rules/#cwe-1067) | information | This query likely scans the whole table. |
| [`cwe-1068`](https://benomahony.github.io/zanity/rules/#cwe-1068) | warning | The implementation differs from its documented design. |
| [`cwe-1070`](https://benomahony.github.io/zanity/rules/#cwe-1070) | warning | A serialisable class holds fields that cannot be serialised. |
| [`cwe-1072`](https://benomahony.github.io/zanity/rules/#cwe-1072) | information | A new database connection is opened for each operation. |
| [`cwe-1073`](https://benomahony.github.io/zanity/rules/#cwe-1073) | information | This makes many separate data accesses. |
| [`cwe-1074`](https://benomahony.github.io/zanity/rules/#cwe-1074) | information | A class in this file has too deep an inheritance chain. |
| [`cwe-1083`](https://benomahony.github.io/zanity/rules/#cwe-1083) | warning | Data is accessed outside the designated data manager. |
| [`cwe-1084`](https://benomahony.github.io/zanity/rules/#cwe-1084) | information | This function does many data or file operations. |
| [`cwe-1085`](https://benomahony.github.io/zanity/rules/#cwe-1085) | information | The function contains a lot of commented-out code. |
| [`cwe-1086`](https://benomahony.github.io/zanity/rules/#cwe-1086) | information | A class in this file has too many direct subclasses. |
| [`cwe-1088`](https://benomahony.github.io/zanity/rules/#cwe-1088) | warning | A remote call has no timeout and can hang forever. |
| [`cwe-1089`](https://benomahony.github.io/zanity/rules/#cwe-1089) | information | This large table has too many indexes, slowing writes. |
| [`cwe-1090`](https://benomahony.github.io/zanity/rules/#cwe-1090) | information | This reaches into another class's internals. |
| [`cwe-1091`](https://benomahony.github.io/zanity/rules/#cwe-1091) | warning | An object is not disposed after use. |
| [`cwe-1092`](https://benomahony.github.io/zanity/rules/#cwe-1092) | information | The same function is used across several layers. |
| [`cwe-1094`](https://benomahony.github.io/zanity/rules/#cwe-1094) | information | This query can scan a huge range of rows. |
| [`cwe-1095`](https://benomahony.github.io/zanity/rules/#cwe-1095) | warning | The loop body changes the value its condition depends on. |
| [`cwe-1096`](https://benomahony.github.io/zanity/rules/#cwe-1096) | error | Singleton creation is not synchronised. |
| [`cwe-1097`](https://benomahony.github.io/zanity/rules/#cwe-1097) | information | A stored class cannot be compared correctly. |
| [`cwe-1099`](https://benomahony.github.io/zanity/rules/#cwe-1099) | information | Names in this file follow inconsistent conventions. |
| [`cwe-1100`](https://benomahony.github.io/zanity/rules/#cwe-1100) | information | System-dependent code is scattered through this file. |
| [`cwe-1101`](https://benomahony.github.io/zanity/rules/#cwe-1101) | information | This depends on generated code that needs a special runtime. |
| [`cwe-1102`](https://benomahony.github.io/zanity/rules/#cwe-1102) | warning | This depends on how a particular machine represents data. |
| [`cwe-1103`](https://benomahony.github.io/zanity/rules/#cwe-1103) | information | A third-party component used here is not available on every target platform. |
| [`cwe-1104`](https://benomahony.github.io/zanity/rules/#cwe-1104) | warning | This relies on an unmaintained third-party component. |
| [`cwe-1105`](https://benomahony.github.io/zanity/rules/#cwe-1105) | information | Machine-dependent code is not encapsulated in this file. |
| [`cwe-1106`](https://benomahony.github.io/zanity/rules/#cwe-1106) | information | A value likely to change is a bare literal. |
| [`cwe-1107`](https://benomahony.github.io/zanity/rules/#cwe-1107) | information | Constants in this file are duplicated or scattered. |
| [`cwe-1108`](https://benomahony.github.io/zanity/rules/#cwe-1108) | warning | The function relies on global variables. |
| [`cwe-1109`](https://benomahony.github.io/zanity/rules/#cwe-1109) | warning | One variable is used for several purposes. |
| [`cwe-1110`](https://benomahony.github.io/zanity/rules/#cwe-1110) | information | Important design aspects of this code are undocumented. |
| [`cwe-1111`](https://benomahony.github.io/zanity/rules/#cwe-1111) | information | This interface does not document its inputs, outputs or errors. |
| [`cwe-1112`](https://benomahony.github.io/zanity/rules/#cwe-1112) | information | Settings that control execution are undocumented. |
| [`cwe-1113`](https://benomahony.github.io/zanity/rules/#cwe-1113) | information | Comments in this file use inconsistent styles. |
| [`cwe-1114`](https://benomahony.github.io/zanity/rules/#cwe-1114) | information | Whitespace in this file is inconsistent. |
| [`cwe-1115`](https://benomahony.github.io/zanity/rules/#cwe-1115) | information | This file has no standard header. |
| [`cwe-1116`](https://benomahony.github.io/zanity/rules/#cwe-1116) | warning | A comment does not match the code. |
| [`cwe-1117`](https://benomahony.github.io/zanity/rules/#cwe-1117) | information | The function's behaviour is not summarised. |
| [`cwe-1118`](https://benomahony.github.io/zanity/rules/#cwe-1118) | information | How this code reports errors is undocumented. |
| [`cwe-1119`](https://benomahony.github.io/zanity/rules/#cwe-1119) | warning | Too many unconditional jumps make control flow hard to follow. |
| [`cwe-112`](https://benomahony.github.io/zanity/rules/#cwe-112) | warning | Untrusted XML is used without checking it matches the expected schema. |
| [`cwe-1122`](https://benomahony.github.io/zanity/rules/#cwe-1122) | information | The function is dense with operators and operands. |
| [`cwe-1123`](https://benomahony.github.io/zanity/rules/#cwe-1123) | warning | Code is changed at runtime, which makes behaviour hard to predict. |
| [`cwe-1125`](https://benomahony.github.io/zanity/rules/#cwe-1125) | information | This exposes more entry points than needed. |
| [`cwe-1127`](https://benomahony.github.io/zanity/rules/#cwe-1127) | warning | The build does not enable strict compiler warnings. |
| [`cwe-115`](https://benomahony.github.io/zanity/rules/#cwe-115) | warning | Input could be read differently from what was meant, in a way that affects security. |
| [`cwe-1173`](https://benomahony.github.io/zanity/rules/#cwe-1173) | warning | Input validation bypasses or misuses the validation framework. |
| [`cwe-1220`](https://benomahony.github.io/zanity/rules/#cwe-1220) | warning | Access control is too coarse. |
| [`cwe-1230`](https://benomahony.github.io/zanity/rules/#cwe-1230) | warning | Metadata reveals information about a protected resource. |
| [`cwe-1235`](https://benomahony.github.io/zanity/rules/#cwe-1235) | information | Boxing in hot code is slow. |
| [`cwe-1236`](https://benomahony.github.io/zanity/rules/#cwe-1236) | warning | Values in this CSV can run as spreadsheet formulas. |
| [`cwe-1240`](https://benomahony.github.io/zanity/rules/#cwe-1240) | error | Cryptography is hand-rolled or non-standard. |
| [`cwe-1241`](https://benomahony.github.io/zanity/rules/#cwe-1241) | error | The random number algorithm is predictable. |
| [`cwe-1265`](https://benomahony.github.io/zanity/rules/#cwe-1265) | warning | A nested call can re-enter code that is not reentrant. |
| [`cwe-1285`](https://benomahony.github.io/zanity/rules/#cwe-1285) | error | An index or offset from input is not checked against bounds. |
| [`cwe-1286`](https://benomahony.github.io/zanity/rules/#cwe-1286) | warning | External input is not checked for well-formed syntax. |
| [`cwe-1287`](https://benomahony.github.io/zanity/rules/#cwe-1287) | warning | The type of an external value is assumed. |
| [`cwe-1288`](https://benomahony.github.io/zanity/rules/#cwe-1288) | warning | Related fields in external input are not checked for consistency. |
| [`cwe-1289`](https://benomahony.github.io/zanity/rules/#cwe-1289) | error | Untrusted input equivalent to an unsafe value is not rejected. |
| [`cwe-129`](https://benomahony.github.io/zanity/rules/#cwe-129) | error | An index from input is not checked. |
| [`cwe-130`](https://benomahony.github.io/zanity/rules/#cwe-130) | error | A length field from input is trusted without checking the real data size. |
| [`cwe-1322`](https://benomahony.github.io/zanity/rules/#cwe-1322) | error | Blocking work inside async code stalls the event loop. |
| [`cwe-1327`](https://benomahony.github.io/zanity/rules/#cwe-1327) | warning | The service listens on every interface. |
| [`cwe-1335`](https://benomahony.github.io/zanity/rules/#cwe-1335) | error | The shift amount can be negative or too large. |
| [`cwe-1339`](https://benomahony.github.io/zanity/rules/#cwe-1339) | error | Floating point loses the precision this value needs. |
| [`cwe-1341`](https://benomahony.github.io/zanity/rules/#cwe-1341) | error | A resource can be released twice. |
| [`cwe-140`](https://benomahony.github.io/zanity/rules/#cwe-140) | warning | An untrusted value could contain the delimiter and split or merge fields. |
| [`cwe-15`](https://benomahony.github.io/zanity/rules/#cwe-15) | warning | Input decides a system or configuration setting. |
| [`cwe-166`](https://benomahony.github.io/zanity/rules/#cwe-166) | warning | Input missing an expected delimiter or terminator is not handled. |
| [`cwe-167`](https://benomahony.github.io/zanity/rules/#cwe-167) | warning | Extra special characters in input are not handled. |
| [`cwe-168`](https://benomahony.github.io/zanity/rules/#cwe-168) | warning | Unbalanced or badly nested pairs in input are not handled. |
| [`cwe-178`](https://benomahony.github.io/zanity/rules/#cwe-178) | warning | Case is handled differently here than where the value is used, so a different case can bypass the check. |
| [`cwe-179`](https://benomahony.github.io/zanity/rules/#cwe-179) | warning | Input is validated before it is transformed, so the transformed value is not checked. |
| [`cwe-182`](https://benomahony.github.io/zanity/rules/#cwe-182) | warning | Removing dangerous text once can leave dangerous text behind. |
| [`cwe-183`](https://benomahony.github.io/zanity/rules/#cwe-183) | warning | The allow list admits values that are not safe. |
| [`cwe-184`](https://benomahony.github.io/zanity/rules/#cwe-184) | warning | The deny list misses dangerous values. |
| [`cwe-186`](https://benomahony.github.io/zanity/rules/#cwe-186) | warning | The regular expression misses some of the values it should catch. |
| [`cwe-190`](https://benomahony.github.io/zanity/rules/#cwe-190) | error | This integer arithmetic can overflow and produce a small or negative value. |
| [`cwe-191`](https://benomahony.github.io/zanity/rules/#cwe-191) | error | This subtraction can wrap around below zero. |
| [`cwe-193`](https://benomahony.github.io/zanity/rules/#cwe-193) | error | A bound here is off by one. |
| [`cwe-197`](https://benomahony.github.io/zanity/rules/#cwe-197) | error | Casting to a smaller type can lose data. |
| [`cwe-201`](https://benomahony.github.io/zanity/rules/#cwe-201) | warning | Sensitive fields are included in data sent to someone who should not see them. |
| [`cwe-204`](https://benomahony.github.io/zanity/rules/#cwe-204) | warning | Different responses reveal internal state, such as whether an account exists. |
| [`cwe-205`](https://benomahony.github.io/zanity/rules/#cwe-205) | information | Observable behaviour reveals internal or secret state. |
| [`cwe-208`](https://benomahony.github.io/zanity/rules/#cwe-208) | warning | Comparing secrets this way leaks how much of them matched through timing. |
| [`cwe-212`](https://benomahony.github.io/zanity/rules/#cwe-212) | warning | Sensitive information is left in data that is stored or shared. |
| [`cwe-213`](https://benomahony.github.io/zanity/rules/#cwe-213) | information | This shares information that others would consider sensitive. |
| [`cwe-214`](https://benomahony.github.io/zanity/rules/#cwe-214) | warning | A secret is passed on the command line or in the environment, where other processes can read it. |
| [`cwe-222`](https://benomahony.github.io/zanity/rules/#cwe-222) | information | Security-relevant information is truncated, which can hide an attack. |
| [`cwe-223`](https://benomahony.github.io/zanity/rules/#cwe-223) | information | A security-relevant action is not recorded with who, what and the outcome. |
| [`cwe-224`](https://benomahony.github.io/zanity/rules/#cwe-224) | information | Security events are recorded under an alias rather than the real identity. |
| [`cwe-229`](https://benomahony.github.io/zanity/rules/#cwe-229) | warning | Missing, empty or repeated values in external input are not handled. |
| [`cwe-233`](https://benomahony.github.io/zanity/rules/#cwe-233) | warning | Missing or unexpected fields in external input are not handled. |
| [`cwe-237`](https://benomahony.github.io/zanity/rules/#cwe-237) | warning | Nested fields of external input are read without checking its structure. |
| [`cwe-241`](https://benomahony.github.io/zanity/rules/#cwe-241) | warning | A value from external input is used without checking its type. |
| [`cwe-248`](https://benomahony.github.io/zanity/rules/#cwe-248) | warning | An exception can escape here and crash the program or expose details. |
| [`cwe-252`](https://benomahony.github.io/zanity/rules/#cwe-252) | warning | A call that can fail has its result ignored. |
| [`cwe-253`](https://benomahony.github.io/zanity/rules/#cwe-253) | warning | The return value is checked the wrong way, so failures can be missed. |
| [`cwe-261`](https://benomahony.github.io/zanity/rules/#cwe-261) | error | A password is only encoded, which anyone can reverse. |
| [`cwe-262`](https://benomahony.github.io/zanity/rules/#cwe-262) | information | Passwords have no age or rotation mechanism. |
| [`cwe-263`](https://benomahony.github.io/zanity/rules/#cwe-263) | information | The password expiry period is very long. |
| [`cwe-266`](https://benomahony.github.io/zanity/rules/#cwe-266) | error | A privilege is granted to someone who should not have it. |
| [`cwe-267`](https://benomahony.github.io/zanity/rules/#cwe-267) | warning | A privilege allows more than it is meant to. |
| [`cwe-268`](https://benomahony.github.io/zanity/rules/#cwe-268) | warning | Combining privileges here allows an action neither should permit alone. |
| [`cwe-270`](https://benomahony.github.io/zanity/rules/#cwe-270) | error | Privileges may not be restored after switching context, especially on an error. |
| [`cwe-273`](https://benomahony.github.io/zanity/rules/#cwe-273) | error | Dropping privileges is not checked, so the code may keep running privileged. |
| [`cwe-274`](https://benomahony.github.io/zanity/rules/#cwe-274) | warning | Missing privileges are not handled, so the code may continue in a bad state. |
| [`cwe-277`](https://benomahony.github.io/zanity/rules/#cwe-277) | warning | Objects created later will inherit insecure permissions. |
| [`cwe-278`](https://benomahony.github.io/zanity/rules/#cwe-278) | warning | Insecure permissions are carried over from the source. |
| [`cwe-280`](https://benomahony.github.io/zanity/rules/#cwe-280) | warning | A permission failure is not handled and can leave state invalid. |
| [`cwe-281`](https://benomahony.github.io/zanity/rules/#cwe-281) | warning | The copy ends up with looser permissions than the original. |
| [`cwe-283`](https://benomahony.github.io/zanity/rules/#cwe-283) | warning | A security-critical resource in a shared location is trusted without checking its owner. |
| [`cwe-289`](https://benomahony.github.io/zanity/rules/#cwe-289) | error | An alternate name for the same user or resource can bypass this check. |
| [`cwe-290`](https://benomahony.github.io/zanity/rules/#cwe-290) | error | Authentication relies on something the caller can fake. |
| [`cwe-294`](https://benomahony.github.io/zanity/rules/#cwe-294) | error | A captured authentication message can be replayed. |
| [`cwe-301`](https://benomahony.github.io/zanity/rules/#cwe-301) | error | The challenge-response can be answered by reflecting the challenge back. |
| [`cwe-303`](https://benomahony.github.io/zanity/rules/#cwe-303) | error | An authentication algorithm is implemented incorrectly and may be bypassed. |
| [`cwe-305`](https://benomahony.github.io/zanity/rules/#cwe-305) | error | A separate flaw lets callers skip authentication. |
| [`cwe-306`](https://benomahony.github.io/zanity/rules/#cwe-306) | error | A critical action runs without authenticating the caller. |
| [`cwe-308`](https://benomahony.github.io/zanity/rules/#cwe-308) | warning | A high-risk operation relies on a single factor. |
| [`cwe-309`](https://benomahony.github.io/zanity/rules/#cwe-309) | information | Authentication relies on passwords alone. |
| [`cwe-322`](https://benomahony.github.io/zanity/rules/#cwe-322) | error | The key exchange does not check who is on the other end. |
| [`cwe-324`](https://benomahony.github.io/zanity/rules/#cwe-324) | warning | A key or credential is used without checking its expiry. |
| [`cwe-325`](https://benomahony.github.io/zanity/rules/#cwe-325) | error | A required cryptographic step is missing, so the protection is weaker than it looks. |
| [`cwe-334`](https://benomahony.github.io/zanity/rules/#cwe-334) | error | The random value has too few possibilities and can be guessed. |
| [`cwe-342`](https://benomahony.github.io/zanity/rules/#cwe-342) | error | The next value can be predicted from previous ones. |
| [`cwe-343`](https://benomahony.github.io/zanity/rules/#cwe-343) | warning | The next value's range can be predicted from earlier ones. |
| [`cwe-344`](https://benomahony.github.io/zanity/rules/#cwe-344) | warning | A value that should vary by environment is hard coded. |
| [`cwe-346`](https://benomahony.github.io/zanity/rules/#cwe-346) | error | The sender of this data is not verified. |
| [`cwe-347`](https://benomahony.github.io/zanity/rules/#cwe-347) | error | Signed data is used without a correct signature check. |
| [`cwe-348`](https://benomahony.github.io/zanity/rules/#cwe-348) | warning | A value is read from a less trusted source when a more trusted one exists. |
| [`cwe-349`](https://benomahony.github.io/zanity/rules/#cwe-349) | error | Untrusted extra data is accepted along with trusted data. |
| [`cwe-351`](https://benomahony.github.io/zanity/rules/#cwe-351) | warning | Different kinds of values are treated alike in a security decision. |
| [`cwe-353`](https://benomahony.github.io/zanity/rules/#cwe-353) | warning | Data has no integrity check. |
| [`cwe-354`](https://benomahony.github.io/zanity/rules/#cwe-354) | error | The integrity value is not checked, or is checked wrongly. |
| [`cwe-356`](https://benomahony.github.io/zanity/rules/#cwe-356) | information | A dangerous action runs without warning the user. |
| [`cwe-357`](https://benomahony.github.io/zanity/rules/#cwe-357) | information | The warning about a dangerous action is easy to miss. |
| [`cwe-358`](https://benomahony.github.io/zanity/rules/#cwe-358) | error | A security check required by the standard is missing or wrong. |
| [`cwe-359`](https://benomahony.github.io/zanity/rules/#cwe-359) | error | Personal information is exposed to someone not authorised to see it. |
| [`cwe-360`](https://benomahony.github.io/zanity/rules/#cwe-360) | warning | Events are trusted without checking who sent them. |
| [`cwe-366`](https://benomahony.github.io/zanity/rules/#cwe-366) | error | Shared data is used across threads without synchronisation. |
| [`cwe-367`](https://benomahony.github.io/zanity/rules/#cwe-367) | error | The resource can change between the check and the use. |
| [`cwe-368`](https://benomahony.github.io/zanity/rules/#cwe-368) | warning | Another actor can act in the middle of this context switch. |
| [`cwe-372`](https://benomahony.github.io/zanity/rules/#cwe-372) | warning | The code can mistake which state it is in. |
| [`cwe-374`](https://benomahony.github.io/zanity/rules/#cwe-374) | warning | Untrusted code receives a mutable object this code relies on and can change it. |
| [`cwe-375`](https://benomahony.github.io/zanity/rules/#cwe-375) | warning | The caller can modify internal state through the returned reference. |
| [`cwe-378`](https://benomahony.github.io/zanity/rules/#cwe-378) | error | The temporary file is predictable or readable by others. |
| [`cwe-379`](https://benomahony.github.io/zanity/rules/#cwe-379) | warning | The temporary file sits in a directory other users can access. |
| [`cwe-385`](https://benomahony.github.io/zanity/rules/#cwe-385) | information | Secret information affects observable timing. |
| [`cwe-386`](https://benomahony.github.io/zanity/rules/#cwe-386) | warning | The same name is looked up twice and could refer to different objects. |
| [`cwe-392`](https://benomahony.github.io/zanity/rules/#cwe-392) | warning | The function fails without telling its caller. |
| [`cwe-393`](https://benomahony.github.io/zanity/rules/#cwe-393) | warning | The returned status does not match what happened. |
| [`cwe-394`](https://benomahony.github.io/zanity/rules/#cwe-394) | warning | A valid but unexpected return value is not handled. |
| [`cwe-401`](https://benomahony.github.io/zanity/rules/#cwe-401) | error | Allocated memory can leak. |
| [`cwe-403`](https://benomahony.github.io/zanity/rules/#cwe-403) | warning | The child process inherits sensitive open handles. |
| [`cwe-404`](https://benomahony.github.io/zanity/rules/#cwe-404) | warning | A resource is not released correctly. |
| [`cwe-407`](https://benomahony.github.io/zanity/rules/#cwe-407) | warning | The worst-case cost grows badly with input size. |
| [`cwe-408`](https://benomahony.github.io/zanity/rules/#cwe-408) | warning | Expensive work runs before the caller is authenticated. |
| [`cwe-409`](https://benomahony.github.io/zanity/rules/#cwe-409) | error | Decompressing input has no size limit, so a small bomb can exhaust memory or disk. |
| [`cwe-410`](https://benomahony.github.io/zanity/rules/#cwe-410) | information | The resource pool can be exhausted by a burst of requests. |
| [`cwe-412`](https://benomahony.github.io/zanity/rules/#cwe-412) | warning | An outside actor can take this lock and block the program. |
| [`cwe-413`](https://benomahony.github.io/zanity/rules/#cwe-413) | error | A shared resource is used without the exclusive lock it needs. |
| [`cwe-414`](https://benomahony.github.io/zanity/rules/#cwe-414) | warning | The lock is not checked before a sensitive operation. |
| [`cwe-419`](https://benomahony.github.io/zanity/rules/#cwe-419) | error | Restricted functionality is reachable on an unprotected channel. |
| [`cwe-420`](https://benomahony.github.io/zanity/rules/#cwe-420) | error | An alternate path has weaker protection than the main one. |
| [`cwe-421`](https://benomahony.github.io/zanity/rules/#cwe-421) | warning | Another actor can reach this secondary channel before the intended user. |
| [`cwe-424`](https://benomahony.github.io/zanity/rules/#cwe-424) | error | An alternate path skips the protections on the main one. |
| [`cwe-425`](https://benomahony.github.io/zanity/rules/#cwe-425) | error | A restricted resource is served without an authorisation check. |
| [`cwe-428`](https://benomahony.github.io/zanity/rules/#cwe-428) | warning | An unquoted path with spaces can run the wrong program. |
| [`cwe-430`](https://benomahony.github.io/zanity/rules/#cwe-430) | warning | The handler is chosen from untrusted information and can be the wrong one. |
| [`cwe-431`](https://benomahony.github.io/zanity/rules/#cwe-431) | warning | A case, event or exception that can occur has no handler. |
| [`cwe-434`](https://benomahony.github.io/zanity/rules/#cwe-434) | error | Uploaded files of any type are accepted and could be executed. |
| [`cwe-437`](https://benomahony.github.io/zanity/rules/#cwe-437) | warning | This intermediary can interpret data differently from the endpoint. |
| [`cwe-439`](https://benomahony.github.io/zanity/rules/#cwe-439) | information | This relies on behaviour that may change between versions. |
| [`cwe-440`](https://benomahony.github.io/zanity/rules/#cwe-440) | warning | The function does not behave as specified. |
| [`cwe-444`](https://benomahony.github.io/zanity/rules/#cwe-444) | error | Ambiguous HTTP framing could be read differently here and downstream, allowing request smuggling. |
| [`cwe-447`](https://benomahony.github.io/zanity/rules/#cwe-447) | warning | A security feature appears to work but does nothing. |
| [`cwe-448`](https://benomahony.github.io/zanity/rules/#cwe-448) | information | An obsolete feature is offered without warning. |
| [`cwe-449`](https://benomahony.github.io/zanity/rules/#cwe-449) | warning | The action performed differs from what the user asked for. |
| [`cwe-454`](https://benomahony.github.io/zanity/rules/#cwe-454) | error | Critical internal state is initialised from untrusted input. |
| [`cwe-455`](https://benomahony.github.io/zanity/rules/#cwe-455) | error | Startup continues after a security setup step fails. |
| [`cwe-456`](https://benomahony.github.io/zanity/rules/#cwe-456) | warning | A critical variable is not initialised. |
| [`cwe-457`](https://benomahony.github.io/zanity/rules/#cwe-457) | error | A variable can be read before it is assigned. |
| [`cwe-459`](https://benomahony.github.io/zanity/rules/#cwe-459) | warning | Temporary resources are not cleaned up on every path. |
| [`cwe-472`](https://benomahony.github.io/zanity/rules/#cwe-472) | error | A value the client can change is trusted as fixed. |
| [`cwe-474`](https://benomahony.github.io/zanity/rules/#cwe-474) | information | This relies on a function that behaves differently across platforms or versions. |
| [`cwe-475`](https://benomahony.github.io/zanity/rules/#cwe-475) | warning | The API is called with arguments that give undefined behaviour. |
| [`cwe-476`](https://benomahony.github.io/zanity/rules/#cwe-476) | error | A value that can be null is used without checking. |
| [`cwe-487`](https://benomahony.github.io/zanity/rules/#cwe-487) | warning | Package visibility is not a security boundary. |
| [`cwe-488`](https://benomahony.github.io/zanity/rules/#cwe-488) | error | Data for one session is kept where another session can reach it. |
| [`cwe-497`](https://benomahony.github.io/zanity/rules/#cwe-497) | warning | System details are exposed to people who should not see them. |
| [`cwe-501`](https://benomahony.github.io/zanity/rules/#cwe-501) | warning | Untrusted data is mixed into a trusted structure. |
| [`cwe-515`](https://benomahony.github.io/zanity/rules/#cwe-515) | information | Information may leak through a covert storage channel. |
| [`cwe-524`](https://benomahony.github.io/zanity/rules/#cwe-524) | warning | Sensitive data is cached where others can read it. |
| [`cwe-538`](https://benomahony.github.io/zanity/rules/#cwe-538) | error | Sensitive data is written where others can read it. |
| [`cwe-543`](https://benomahony.github.io/zanity/rules/#cwe-543) | error | Two threads can create the singleton at once. |
| [`cwe-544`](https://benomahony.github.io/zanity/rules/#cwe-544) | information | Errors are handled differently from the rest of the codebase. |
| [`cwe-549`](https://benomahony.github.io/zanity/rules/#cwe-549) | warning | A password is shown on screen while being entered. |
| [`cwe-551`](https://benomahony.github.io/zanity/rules/#cwe-551) | error | Authorisation checks the request before it is canonicalised, so encoded forms can bypass it. |
| [`cwe-563`](https://benomahony.github.io/zanity/rules/#cwe-563) | information | A value is assigned and never used. |
| [`cwe-564`](https://benomahony.github.io/zanity/rules/#cwe-564) | error | Input is concatenated into an ORM query. |
| [`cwe-565`](https://benomahony.github.io/zanity/rules/#cwe-565) | error | A security decision trusts a cookie the client can change. |
| [`cwe-567`](https://benomahony.github.io/zanity/rules/#cwe-567) | error | Shared data is accessed from several threads without synchronisation. |
| [`cwe-587`](https://benomahony.github.io/zanity/rules/#cwe-587) | error | A pointer is set to a fixed address that will not be valid everywhere. |
| [`cwe-603`](https://benomahony.github.io/zanity/rules/#cwe-603) | error | Authentication happens only in the client, which a modified client can skip. |
| [`cwe-605`](https://benomahony.github.io/zanity/rules/#cwe-605) | warning | Another process can bind the same port and intercept traffic. |
| [`cwe-606`](https://benomahony.github.io/zanity/rules/#cwe-606) | error | Input controls how many times this loop runs. |
| [`cwe-609`](https://benomahony.github.io/zanity/rules/#cwe-609) | error | Double-checked locking without a volatile or atomic field can see a half-built object. |
| [`cwe-617`](https://benomahony.github.io/zanity/rules/#cwe-617) | warning | Bad input from outside the program is rejected with an assertion, which crashes with a traceback and disappears when assertions are disabled. |
| [`cwe-618`](https://benomahony.github.io/zanity/rules/#cwe-618) | error | Web content can call a dangerous method outside the sandbox. |
| [`cwe-619`](https://benomahony.github.io/zanity/rules/#cwe-619) | warning | A database cursor can be left open. |
| [`cwe-620`](https://benomahony.github.io/zanity/rules/#cwe-620) | error | The password can be changed without re-authenticating. |
| [`cwe-628`](https://benomahony.github.io/zanity/rules/#cwe-628) | error | A call passes the wrong arguments. |
| [`cwe-639`](https://benomahony.github.io/zanity/rules/#cwe-639) | error | Changing the ID in the request reaches another user's data. |
| [`cwe-640`](https://benomahony.github.io/zanity/rules/#cwe-640) | error | Password recovery is weak. |
| [`cwe-641`](https://benomahony.github.io/zanity/rules/#cwe-641) | warning | A resource name built from input is not restricted. |
| [`cwe-645`](https://benomahony.github.io/zanity/rules/#cwe-645) | information | The lockout is easy to trigger against other users. |
| [`cwe-648`](https://benomahony.github.io/zanity/rules/#cwe-648) | error | A privileged API is used incorrectly. |
| [`cwe-649`](https://benomahony.github.io/zanity/rules/#cwe-649) | error | Encrypted or obfuscated client data can be tampered with undetected. |
| [`cwe-652`](https://benomahony.github.io/zanity/rules/#cwe-652) | error | Input is written into an XQuery expression. |
| [`cwe-653`](https://benomahony.github.io/zanity/rules/#cwe-653) | warning | Operations needing different privileges are not isolated. |
| [`cwe-654`](https://benomahony.github.io/zanity/rules/#cwe-654) | warning | Access depends on a single condition. |
| [`cwe-656`](https://benomahony.github.io/zanity/rules/#cwe-656) | warning | Security relies on obscurity. |
| [`cwe-662`](https://benomahony.github.io/zanity/rules/#cwe-662) | error | Exclusive access to a shared resource is not guaranteed. |
| [`cwe-663`](https://benomahony.github.io/zanity/rules/#cwe-663) | warning | A non-reentrant function is used where calls can interleave. |
| [`cwe-665`](https://benomahony.github.io/zanity/rules/#cwe-665) | warning | A resource is not initialised correctly. |
| [`cwe-667`](https://benomahony.github.io/zanity/rules/#cwe-667) | error | Lock handling is incorrect. |
| [`cwe-672`](https://benomahony.github.io/zanity/rules/#cwe-672) | error | A resource is used after it expired or was released. |
| [`cwe-681`](https://benomahony.github.io/zanity/rules/#cwe-681) | error | This numeric conversion can lose data or change sign. |
| [`cwe-682`](https://benomahony.github.io/zanity/rules/#cwe-682) | error | This calculation gives the wrong result. |
| [`cwe-694`](https://benomahony.github.io/zanity/rules/#cwe-694) | warning | The identifier may match more than one resource. |
| [`cwe-695`](https://benomahony.github.io/zanity/rules/#cwe-695) | warning | This bypasses the framework using forbidden low-level calls. |
| [`cwe-698`](https://benomahony.github.io/zanity/rules/#cwe-698) | error | Code keeps running after the redirect. |
| [`cwe-703`](https://benomahony.github.io/zanity/rules/#cwe-703) | warning | A common failure of this operation is missed or ignored. |
| [`cwe-704`](https://benomahony.github.io/zanity/rules/#cwe-704) | error | A type conversion here is incorrect. |
| [`cwe-708`](https://benomahony.github.io/zanity/rules/#cwe-708) | warning | A resource is given to the wrong owner. |
| [`cwe-732`](https://benomahony.github.io/zanity/rules/#cwe-732) | error | A critical resource gets permissions that are too broad. |
| [`cwe-733`](https://benomahony.github.io/zanity/rules/#cwe-733) | warning | The compiler may remove this security-critical code. |
| [`cwe-749`](https://benomahony.github.io/zanity/rules/#cwe-749) | error | A dangerous operation is exposed without restriction. |
| [`cwe-756`](https://benomahony.github.io/zanity/rules/#cwe-756) | warning | Default error pages can expose internal details. |
| [`cwe-758`](https://benomahony.github.io/zanity/rules/#cwe-758) | warning | The code relies on behaviour that is not guaranteed. |
| [`cwe-76`](https://benomahony.github.io/zanity/rules/#cwe-76) | warning | Dangerous input is filtered in one form but equivalent forms get through. |
| [`cwe-764`](https://benomahony.github.io/zanity/rules/#cwe-764) | error | A lock can be taken twice. |
| [`cwe-765`](https://benomahony.github.io/zanity/rules/#cwe-765) | error | A lock can be released twice. |
| [`cwe-766`](https://benomahony.github.io/zanity/rules/#cwe-766) | warning | A critical field is public. |
| [`cwe-767`](https://benomahony.github.io/zanity/rules/#cwe-767) | warning | A public method exposes critical private state. |
| [`cwe-77`](https://benomahony.github.io/zanity/rules/#cwe-77) | error | Input is written into a command without neutralising it. |
| [`cwe-771`](https://benomahony.github.io/zanity/rules/#cwe-771) | warning | A resource is allocated and then lost, so it cannot be released. |
| [`cwe-772`](https://benomahony.github.io/zanity/rules/#cwe-772) | warning | A resource is not released on every path. |
| [`cwe-775`](https://benomahony.github.io/zanity/rules/#cwe-775) | warning | A file or handle is not closed on every path. |
| [`cwe-778`](https://benomahony.github.io/zanity/rules/#cwe-778) | warning | A security-critical event is not logged, or is logged without key details. |
| [`cwe-779`](https://benomahony.github.io/zanity/rules/#cwe-779) | information | This logs much more than needed. |
| [`cwe-791`](https://benomahony.github.io/zanity/rules/#cwe-791) | warning | The filter misses some special elements. |
| [`cwe-804`](https://benomahony.github.io/zanity/rules/#cwe-804) | warning | The CAPTCHA can be solved automatically. |
| [`cwe-807`](https://benomahony.github.io/zanity/rules/#cwe-807) | error | A security decision trusts input the caller can change. |
| [`cwe-820`](https://benomahony.github.io/zanity/rules/#cwe-820) | error | A shared resource is used concurrently without synchronisation. |
| [`cwe-821`](https://benomahony.github.io/zanity/rules/#cwe-821) | error | Synchronisation here does not fully protect the shared resource. |
| [`cwe-826`](https://benomahony.github.io/zanity/rules/#cwe-826) | error | A resource is released while still in use. |
| [`cwe-832`](https://benomahony.github.io/zanity/rules/#cwe-832) | error | A lock may be released when it is not held. |
| [`cwe-833`](https://benomahony.github.io/zanity/rules/#cwe-833) | error | Lock ordering here can deadlock. |
| [`cwe-836`](https://benomahony.github.io/zanity/rules/#cwe-836) | error | The stored hash works as a password. |
| [`cwe-837`](https://benomahony.github.io/zanity/rules/#cwe-837) | warning | An action meant to happen once can be repeated. |
| [`cwe-841`](https://benomahony.github.io/zanity/rules/#cwe-841) | error | A workflow step can be run out of order or skipped. |
| [`cwe-842`](https://benomahony.github.io/zanity/rules/#cwe-842) | error | The user is put in the wrong group. |
| [`cwe-908`](https://benomahony.github.io/zanity/rules/#cwe-908) | error | Something may be used before it is initialised. |
| [`cwe-909`](https://benomahony.github.io/zanity/rules/#cwe-909) | warning | A critical resource is left partly uninitialised. |
| [`cwe-910`](https://benomahony.github.io/zanity/rules/#cwe-910) | error | A file descriptor may be used after it is closed. |
| [`cwe-911`](https://benomahony.github.io/zanity/rules/#cwe-911) | error | The reference count can become wrong, leaking or freeing the resource early. |
| [`cwe-914`](https://benomahony.github.io/zanity/rules/#cwe-914) | error | Input chooses which variables are read or written. |
| [`cwe-920`](https://benomahony.github.io/zanity/rules/#cwe-920) | information | This keeps working in a way that drains power. |
| [`cwe-921`](https://benomahony.github.io/zanity/rules/#cwe-921) | warning | Sensitive data is stored where any app or user can read it. |
| [`cwe-924`](https://benomahony.github.io/zanity/rules/#cwe-924) | error | Messages are not protected against tampering in transit. |
| [`cwe-939`](https://benomahony.github.io/zanity/rules/#cwe-939) | error | Any app can invoke this handler. |
| [`cwe-940`](https://benomahony.github.io/zanity/rules/#cwe-940) | error | The source of the incoming channel is not verified. |
| [`cwe-941`](https://benomahony.github.io/zanity/rules/#cwe-941) | error | Outgoing requests may go to the wrong destination. |
| [`cwe-99`](https://benomahony.github.io/zanity/rules/#cwe-99) | error | Input chooses which resource is used. |
| [`ext-arch-001`](https://benomahony.github.io/zanity/rules/#ext-arch-001) | warning | This file depends across a forbidden architectural boundary. |
| [`ext-arch-003`](https://benomahony.github.io/zanity/rules/#ext-arch-003) | warning | The code assumes behaviour not available on every target platform. |
| [`ext-arch-004`](https://benomahony.github.io/zanity/rules/#ext-arch-004) | warning | A public interface changes in a breaking way. |
| [`ext-build-002`](https://benomahony.github.io/zanity/rules/#ext-build-002) | error | A name used here is never defined or imported. |
| [`ext-build-003`](https://benomahony.github.io/zanity/rules/#ext-build-003) | error | A value breaks the declared type contract. |
| [`ext-delivery-001`](https://benomahony.github.io/zanity/rules/#ext-delivery-001) | warning | Old and new versions cannot both handle this change during rollout. |
| [`ext-delivery-002`](https://benomahony.github.io/zanity/rules/#ext-delivery-002) | error | This migration can lose or corrupt existing data. |
| [`ext-delivery-003`](https://benomahony.github.io/zanity/rules/#ext-delivery-003) | warning | Configuration settings contradict each other or their schema. |
| [`ext-delivery-004`](https://benomahony.github.io/zanity/rules/#ext-delivery-004) | warning | The backup or artifact cannot be restored as it is. |
| [`ext-distributed-001`](https://benomahony.github.io/zanity/rules/#ext-distributed-001) | error | A retry or duplicate delivery repeats a side effect that must happen once. |
| [`ext-distributed-002`](https://benomahony.github.io/zanity/rules/#ext-distributed-002) | error | The code assumes consistency or ordering the storage does not guarantee. |
| [`ext-distributed-003`](https://benomahony.github.io/zanity/rules/#ext-distributed-003) | error | A failure between writes to different systems leaves them inconsistent. |
| [`ext-distributed-004`](https://benomahony.github.io/zanity/rules/#ext-distributed-004) | error | Work can continue after the lease is lost. |
| [`ext-domain-001`](https://benomahony.github.io/zanity/rules/#ext-domain-001) | warning | A required case has no code path. |
| [`ext-domain-002`](https://benomahony.github.io/zanity/rules/#ext-domain-002) | error | This business calculation disagrees with the domain rule it implements. |
| [`ext-domain-003`](https://benomahony.github.io/zanity/rules/#ext-domain-003) | error | A state change is allowed that the business state machine forbids. |
| [`ext-domain-004`](https://benomahony.github.io/zanity/rules/#ext-domain-004) | error | Values in different units are combined without converting. |
| [`ext-human-001`](https://benomahony.github.io/zanity/rules/#ext-human-001) | warning | A required interaction is not accessible. |
| [`ext-human-002`](https://benomahony.github.io/zanity/rules/#ext-human-002) | error | The destructive action may not match what the user confirmed. |
| [`ext-human-003`](https://benomahony.github.io/zanity/rules/#ext-human-003) | error | Unsafe combinations of actions are not prevented here. |
| [`ext-human-004`](https://benomahony.github.io/zanity/rules/#ext-human-004) | information | An operational responsibility has no owner or procedure. |
| [`ext-obs-001`](https://benomahony.github.io/zanity/rules/#ext-obs-001) | warning | Success is recorded for an operation that may have failed. |
| [`ext-obs-002`](https://benomahony.github.io/zanity/rules/#ext-obs-002) | warning | The correlation identifier is lost at this handoff. |
| [`ext-obs-003`](https://benomahony.github.io/zanity/rules/#ext-obs-003) | warning | An operational failure happens silently. |
| [`ext-obs-004`](https://benomahony.github.io/zanity/rules/#ext-obs-004) | warning | Unbounded values are used as metric labels, which can explode storage. |
| [`ext-verify-001`](https://benomahony.github.io/zanity/rules/#ext-verify-001) | error | The expected value comes from the implementation, so the test repeats its mistakes. |

</details>

## Contributing

### How it works

```
file ──► tree-sitter parse ──► one query per language ──► capture index ──► single walk ──► findings
                                (tags, locals, textobjects,                   │
                                 zanity.scm)                                 └─► facts ──► cross-file checks
                                                                                         (call graph, names)
```

- **Languages are data.** Each language in `languages/<name>/` is a vendored grammar, the upstream `tags.scm`, nvim-treesitter's `locals.scm` and `textobjects.scm`, and a `zanity.scm` that adds the captures they lack. Library knowledge, such as which calls sleep, mock or allocate, lives in `languages/tables.zon`, one entry per ecosystem. `src/architecture_test.zig` fails the build if any Zig source names a language or a grammar node kind.
- **Rules are written against captures**, a fixed vocabulary such as `@function.name`, `@call.receiver`, `@loop.condition` and `@assertion.message`. The walk keeps a stack of open functions, calls, loops and assertions; roles attach to the construct that encloses them and each construct's checks run when it closes.
- **Cross-file checks run once after all files**, over facts the walk collects: definitions for the naming rules, and functions and calls for the call graph.
- **Memory is fixed.** Every buffer is allocated at startup from the limits in `src/memory.zig`; tree-sitter itself allocates from bump pools, one reset after each file. Exceeding a limit is a clear error naming the limit, not a crash.

### Adding a language

No Zig code changes. Add:

1. the grammar's `parser.c` (and `scanner.c`) under `languages/<name>/grammar/`, with its licence and revision;
2. its query files under `languages/<name>/queries/`, starting from upstream `tags.scm`, `locals.scm` and `textobjects.scm`, then a `zanity.scm` for the rest;
3. an entry in `languages/manifest.zon` and, for a new ecosystem, in `languages/tables.zon`;
4. golden cases under `tests/golden/`.

`zig build test` then lists every capture the language still needs for each rule. Supply it, or list the rule with a reason: under `not_applicable` when the language lacks the construct or its compiler already rejects the mistake, as Go has no `finally`, and under `unsupported` when the rule applies but zanity can't check it yet. `unsupported` is each language's backlog. Every rule a language runs needs a golden case in that language too. `zig build coverage` writes the ones that have none to `tests/golden/untested.txt`, and refuses to add one to a language the file already has: only a new language arrives with gaps.

### The config schema

`zanity.schema.json` is written from the rules and limits in the code by `zig build schema`; a test fails when it is out of date, so run that after adding a rule or a setting.

### Testing

```sh
zig build test              # formatting, then unit, architecture and catalogue tests: the fast loop
zig build test-integration  # the built zanity on the golden fixtures, --fix, the CLI, and its own source
zig build test --fuzz=100K  # fuzz the checker with arbitrary bytes in every language
./scripts/check-all         # optional full validation, including every release target
```

`zig build bench` times `zanity check --rules all` end to end on Zig's standard library, cold, with a private store deleted before every run, and warm, reusing it, beside the fastest this machine could parse the same files. Point it at a large codebase with `-Dcorpus`, or run **Bench** from the Actions tab. CI also queues a separate Bench run against each newly published release tag and does not wait for it to finish. Bench times the latest commit of a large codebase in each language zanity checks (django, vscode, webpack, kubernetes, rust-analyzer, spring-framework, roslyn, swift-syntax, neovim and zig), plus three smaller maintainer projects (lexguard, uv.nvim and zig-typesafe-ai). Each job records the timings and the exact commit it checked in the run's summary:

```sh
git clone --depth 1 https://github.com/kubernetes/kubernetes /tmp/kubernetes
zig build bench -Dcorpus=/tmp/kubernetes
```

For a mixed corpus, use `zig build bench -Dcorpus=/path/to/repo -Dlanguage=zig` (or another adapter name, such as `python`). Bench times the same explicit files in the parser and both CLI builds. Filtered runs measure source files only: directory-walk ignores and project-file checks are not applied. Timed CLI runs print rule statistics rather than individual findings, so filtered comparisons measure analysis rather than formatting. Both builds must support `--statistics`.

It keeps the fastest of three runs of each. Cold means zanity's cache is empty, not the operating system's: the corpus is read once before any timing, so files are already in memory.

For an opt-in rule-cost experiment on Linux or macOS, use:

```sh
zig build bench -Dprofile-rules=true -Dlanguage=zig -Drules=long-file,wide-scope
zig build bench -Dprofile-rules=true -Dcorpus=/path/to/webpack/lib -Dlanguage=javascript
```

The report lists every canonical rule once. With no `-Drules`, it profiles all applicable deterministic rules. With an explicit list, aliases resolve to their canonical rule and the other rules are marked unselected. Pure inference and semantic rules are listed but not timed because this run does not use model services. To also time `slow-test`, pass an existing JUnit XML report with `-Djunit=PATH` (relative to the checkout or absolute). Both sides of each pair read the report, so its file read is shared and the estimate is for checking it against the default 1000 ms threshold. Without a report, `slow-test` is marked `requires_junit`. Where a rule also has a deterministic check, the timing covers that part only. A measured rule with zero findings is not an unmeasured rule.

The opt-in Debug child measures direct CPU inside `long-file` and `wide-scope` when selected, and shows shared parsing, capture matching/indexing and other worker work separately. The ReleaseFast child has no profiling clocks. For each measured rule it compares the same fixed selection with and without that rule over four cold pairs, alternating order and clearing the analysis store each time. It reports process CPU and elapsed time separately. These marginal costs include changes in shared work: they do not add up and are not direct rule CPU. A range including zero does not resolve a difference. The shared process floor runs only an inactive inference question and is not charged to any rule.

This mode can take a long time on a large corpus. Use `-Dlanguage` or `-Drules` to measure a smaller selection. It does not use `-Dcompare` or run in the regular Bench workflow or production binary.

For a separate, opt-in profile of model-dependent rules against a trusted local fixture server:

```sh
zig build bench -Dprofile-rules=true -Dprofile-service=inference -Dprofile-endpoint=http://127.0.0.1:8000 -Drules=misleading-error -Dcorpus=tests/infer/project
zig build bench -Dprofile-rules=true -Dprofile-service=semantic -Dprofile-endpoint=http://127.0.0.1:8080 -Drules=near-synonym -Dcorpus=/path/to/fixture-corpus
```

The fixture must serve System One `/v1/systemone` or OpenAI-compatible `/v1/embeddings`, respectively. Bench sends corpus source or embedding text to that process, so use a fixture you control and a corpus appropriate to share with it. The URL must be a literal `http://127.0.0.1:PORT`; Bench does not use project URLs, inherited endpoint/key environment variables, or credentials. It never calls a model service by default. Pick a small corpus or filter the rule list. The service profile runs one selected rule per cold Debug scan, so whole-process elapsed time includes shared work and is not a marginal rule cost. Fixture requests, HTTP attempts, completed calls, and items are counted separately; summed client-observed request time can overlap and is neither wall time nor real-model latency. No requests is reported explicitly.

Each run also reports zanity's peak memory. `-Dcompare=` takes a branch, tag or commit, builds zanity there in `.zig-cache/bench-compare/<commit>`, and measures it the same way, ending with a table of both and the change; the Bench workflow's `compare` input does the same for each codebase. Each zanity runs its own `--rules all`, so a commit that adds rules does more work; `-Drules=` takes a list as `--rules` does, so passing the older commit's rules compares the same work:

```sh
zig build bench -Dcompare=main
```

`git config core.hooksPath .githooks` turns on the lightweight `pre-commit` formatting check. Pushes do not run local validation or require a clean working tree; CI validates pushed commits. Run `./scripts/check-all` when you want the full local gate: formatting, unit and integration tests, zanity's warning-level self-check, every release build, the generated catalogue check, and the feature-parity ratchet. It checks the current working tree, including uncommitted changes, and stops at the first failure. It requires Zig, Python 3 and `uv`; `uv` supplies the pinned PyYAML dependency for catalogue generation.

`python3 bench/parity/ratchet.py` protects every covered comparison fixture, inference question, and language/rule match count in `bench/parity/results.json`. After the full parity benchmark improves coverage, run it with `--write` and commit the raised `bench/parity/floors.json`; it refuses to write over a regression.

Zig does not prune `.zig-cache`; run `./scripts/zig-cache` when its old content is no longer worth keeping. `./scripts/check-all` also runs `./scripts/zig-cache --check`, which warns above 10 GB without deleting anything. Set `ZANITY_ZIG_CACHE_WARN_MB` to choose a different warning threshold.

Native test parity covers all ten adapters, including Zig, C#, Swift and Lua. `zig build test` requires a positive golden case for each of 12 common deterministic test checks in every language; `zig build test-integration` runs those cases through the binary and verifies the exact findings, including negative controls. Framework assertions include Zig's `std.testing.expect`, equality, string, slice and approximate comparisons. This native gate is independent of the six-language bonsai comparison, whose reference tool does not support Zig, C#, Swift or Lua.

Golden cases in `tests/golden/` run through the real binary and compare where each finding lands, its rule, its severity and the exit code, not the wording. The self-check runs zanity over its own source with every rule and fails on any finding.

### Releasing

Every commit that passes CI on `main` is released automatically, one patch version up from the latest release: the workflow builds each platform on its own runner with `zig build release -Dplatform=<platform> -Dversion=<version>` and publishes the binaries as a GitHub release, tagging that commit. To raise the minor or major version instead, run the CI workflow by hand, which tests and then releases the commit:

```sh
gh workflow run ci -f bump=minor   # or bump=major
```

`zig build release` works locally too; the binaries land in `zig-out/release/` and report themselves as `zanity dev` unless you pass `-Dversion`.

## Licence

zanity is MIT licensed; see `LICENSE`. Grammars and nvim-treesitter queries keep their own licences, alongside them in `languages/`. The CWE data in `catalogue/` is © The MITRE Corporation.
