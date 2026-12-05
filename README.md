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

When a newer release is out, `zanity check` ends with a line saying so, naming the command that installs it. It asks GitHub at most once a day, while the check runs, keeps the answer in `~/.cache/zanity/latest-release`, and waits at most half a second for it once the check is done. The line appears only on a terminal: never in `--agent`, `--json`, `--plain` or `--quiet` output, piped output, a build from source, or when `CI` or `ZANITY_NO_UPDATE_NOTIFIER` is set.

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

`--agent` writes for a coding agent, in about 1% of the bytes of the terminal report once a run has more than a handful of findings: the totals and the command to run next, then the first findings in rule order, errors first, each as `line:column` and its own fix (or its message, without the explanation every finding of its rule shares), with `[--fix]` on those zanity can fix itself. Without a baseline it assigns only the displayed batch, explicitly says when the display is abbreviated, and provides an exact inspection/export command. With a baseline it separates new findings from inherited backlog and assigns new findings only, or the batch explicitly selected with triage filters or pagination. When the behaviour is already correct, the agent must refactor it so that correctness is explicit enough for the rule to verify, rather than suppressing the finding, disabling its rule or excluding its path. `--limit N` sets how many findings it shows in an automatic agent preview (10 by default, 0 for every one); the rules past them are listed by name and count, to look at with `--rules <name>`. It is on by default under Claude Code (when `CLAUDECODE` is set) unless `--json` or `--plain` is given; `ZANITY_AGENT=1` turns it on for any other agent.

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

Some problems are about meaning rather than structure: two names for one idea that share no word, a name that reads like another bounded context's vocabulary, two functions in different files doing one job in different code, or a function whose name, docstring and body tell different stories. `--semantic` finds these by embedding every name, docstring and function body with an embedding model on your own machine, then comparing the vectors. Nothing is sent anywhere else, and no model judges anything: each rule is a cosine against a threshold.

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

Rules marked *production* hold code to what safety-critical software needs and most code doesn't, or need `--infer`, so they run only with `--production` (or `--prod`), `select = ["all"]` or `--rules all`, or when named. The old `--strict` and `select = ["strict"]` are deprecated: they still run every rule, with a warning naming what to write instead, until a later minor release removes them.

**NASA's Power of Ten**

| Rule | Severity | Flags |
|---|---|---|
| `recursion` | warning, *production* | a function that calls itself, directly or through a cycle of calls across files |
| `unbounded-loop` | warning, *production* | a loop with no bound, such as `while True` or `for {}` |
| `dynamic-allocation` | error, *production* | allocation after initialization, in Zig and Rust |
| `long-function` | warning | a function with 60 or more lines of code, not counting blank and comment lines |
| `wide-scope` | warning | a local declared in a wider block than the only one that uses it |
| `assertion-density` | error, *production* | a function with fewer than two assertions that can catch a bug, or a test with no check that can; helpers and fixtures in test files are left to the tests that use them |
| `assertion-message` | warning, *production* | an assertion with no message |
| `assertion-side-effect` | error | an assertion that assigns or calls something that changes state |
| `forbidden-call` | warning | `eval`, `exec` and other calls that run code no one can review |
| `restated-type`, `constant-assertion`, `redundant-null-check`, `conversion-assertion`, `guaranteed-length` | *production* | assertions that cannot fail, which do not count towards density |

**Structure**

| Rule | Severity | Flags |
|---|---|---|
| `long-parameter-list` | warning | more than four parameters; not tests, whose parameters are fixtures, or functions whose signature something else fixes, as for `dead-parameter`. Its fix names the parameters to pass as one value: those whose names share a first or last word, and those with defaults |
| `dead-parameter` | warning | a parameter the function's body never uses; not stubs, tests, `_`-prefixed names, methods an interface fixes such as `__exit__`, overrides of a base class's method, decorated or annotated functions, or functions their file passes as a value, such as a callback (not Zig, whose compiler already rejects these) |
| `passthrough-wrapper` | warning | a function whose whole body passes its own parameters, unchanged and in order, to another call; not one that fixes or transforms an argument, a decorated one, or a method delegating to another object |
| `message-chain` | warning | code that reaches through objects, such as `order.customer.address.city`: three member accesses from a local or parameter, or two from a field of `self`; module paths such as `xml.etree.ElementTree` are fine, and so are tests, which configure mocks and check results this way |
| `duplicated-expression` | warning | a computed expression (a call, an index or arithmetic) written three or more times in one function with nothing it reads changing in between; not plain field reads, calls made for their effect, values returned on separate early exits, calls that make a new object or give a new value each time (`Event()`, `time.monotonic()`), types such as `dict[str, Any]`, or tests, which repeat steps on purpose |
| `structural-twins` | warning | functions whose bodies have the same structure, differing only in names and values, across files; tests and functions under six lines are left out |
| `dead-symbol` | warning | a function, method, class or type nothing anywhere refers to; not exported or `pub` API, decorated or annotated code a framework reaches, tests, or entry points such as `main` |
| `single-impl-abstraction` | information | an interface, trait, protocol or abstract class with exactly one implementation (not Go, whose interfaces are implicit) |
| `cyclic-import` | warning | files that import each other, directly or through other files, reported once per cycle at the import that uses the fewest names, the cheapest to remove; not Python imports inside a function or under `if TYPE_CHECKING:`, JavaScript's `import()`, or TypeScript's `import type`, which make no cycle at run time, imports of a package such as `"react"`, or `import "./setup.js"`, run only for its side effects. TypeScript's `./rules.js` names `rules.ts`, as the compiler reads it, and Java's `com.acme.Policy.Kind` names `Policy.java`; `import com.acme.*` names a package, not a file. Rust's `use` paths are read from the crate root for `crate::`, the parent module for `super::` and the file's own module otherwise; a module is part of the modules it sits in, so `use super::Config` makes no cycle. Python, Zig, JavaScript, TypeScript, Java, Rust and Lua |
| `context-leak` | warning | an import from one `[contexts.*]` of a file in another that its `exports` doesn't list, such as `from billing.ledger import post_entry` in `shipping/` when billing exports only `billing/__init__.py`; not imports within one context, from code in no context or only a domain, of a context with no `exports`, or that make no edge at run time, as cyclic-import reads them. The fix names the exported file to import from, and `--fix` rewrites a Python `from` import to the exported module when that module imports the same names from the same file. Python, Zig, JavaScript, TypeScript, Java, Rust and Lua |
| `extractable-block` | information | in a long function, the longest run of statements that reads at most four names from before it, sets at most one read after it, and doesn't return or break out, so it can become a function of its own; with long-function on, it becomes that finding's fix |
| `swallowed-error` | warning | an error handler that does nothing |
| `empty-block` | warning | an empty block where code was expected |
| `goto-statement` | warning | a `goto`, which makes control flow hard to follow |
| `variadic-parameter` | information, *production* | a parameter that takes any number of arguments, outside decorator wrappers and methods that may override one |
| `deep-nesting` | warning | code nested too deep to follow |
| `complex-function` | warning | a function or test with too many paths through it |
| `long-file` | warning | a file too long to hold in mind |
| `oversized-file` | error | a file too large for zanity to check, such as one over 4 MB, so no other rule checks it |

**Data layout**

| Rule | Severity | Flags |
|---|---|---|
| `allocation-in-loop` | warning, *production* | a call that allocates or copies on every pass of a loop, such as `list(row)`, `slice()`, `clone()`, `ToList()`, `fmt.Sprintf` or `allocPrint`; not one in the loop's iterable, which runs once, an init function, or a call that only adds an element, such as `push`, whose cost is spread over the collection |
| `invariant-in-loop` | warning | a call on every pass of a loop that gives the same value each time, such as `len(items)`, `word.toLowerCase()` or `strings.ToLower(word)`, because the loop neither binds, assigns nor mutates anything it reads; only calls the language's tables list as pure count, such as `len`, `re.compile` and `trim`, so a call that reads or changes state, such as `next()`, is never reported |
| `pointer-collection` | warning, *production* | a collection whose elements each sit behind their own pointer or box, so walking it chases one pointer per element: Rust's `Vec<Box<T>>` and `Rc` or `Arc` elements (not `Box<dyn Trait>`), Zig's `[]*T` and `ArrayList(*T)`, Go's `[]*T` and `map[K]*V`, Java's `List<Integer>` and other boxed primitives, C#'s `List<object>`, `object[]` and `ArrayList`, and Swift's `[Any]` and `[AnyObject]`; not Python, JavaScript, TypeScript or Lua, which have no unboxed collections |
| `field-chain-in-loop` | warning, *production* | two member reads from a loop's element on every pass, such as `row.customer.balance`, which follow a pointer out of each element to another object; longer chains are `message-chain`'s. Python, JavaScript, TypeScript, Java and Lua, where every object field is a reference; not Zig, Rust, Go, C# or Swift, where a struct's fields sit inline |
| `padded-struct` | warning, *production* | a struct that takes more bytes with its fields in the order written than ordered from the largest alignment to the smallest, such as `bool`, `int64`, `bool` (24 bytes, not 16), from each field type's size and alignment in `languages/tables.zon`; only where the compiler keeps that order: Go and Swift structs, C# `struct`s, Rust's `#[repr(C)]` and Zig's `extern struct`. A struct with a field it can't size is left alone |
| `wide-hot-struct` | information, *production* | a loop over structs or objects with many fields that uses only one or two of them on each pass, so most of every element is loaded and unused; needs `--infer` |

**Tests**

| Rule | Severity | Flags |
|---|---|---|
| `long-test` | warning | a test with 50 or more lines of code, not counting blank and comment lines |
| `undocumented-test` | warning | a test with 20 or more lines of code and no docstring, comment or sentence for a name saying which behaviour it checks |
| `eager-test` | warning | a test that makes more than 10 checks, counting assertions and test-framework checks such as `expect` and `assertEquals` |
| `sleep-in-test` | warning | a test that waits on the clock |
| `polling-loop` | warning | a loop in a test that polls with a sleep |
| `nondeterministic-test` | warning | randomness or the current time in a test |
| `test-double` | warning | a mock, stub, spy or patch that replaces real behaviour, in a test or anywhere in a test file, such as a fixture or a `@patch` decorator; not a patch of a boundary the language's tables list, such as `requests.get`, `time.monotonic` or `subprocess.run`, nor a module mock of a package, such as `vi.mock("node:child_process")`, which is how a test is meant to isolate itself. A module mock of the project's own code, such as `vi.mock("./db")` or `jest.mock("@/services/x")`, is reported. Its fix names what a patch replaces |
| `call-verification` | warning | a test that checks how a test double was called, such as `assert_called_with`, `toHaveBeenCalledWith` or `verify(mock)`, rather than what the code did |
| `branching-double` | warning | a test double given behaviour that branches on what it is called with, such as `vi.fn((url) => url.includes("/users") ? users : orders)` or a `mockImplementation` that switches on its arguments: the fake re-implements what it replaces |
| `storage-read-in-test` | warning | a test, or a helper in a test file, that reads the database directly to check what the code did, such as Drizzle's or Prisma's `findMany`/`findFirst`, `db.select().from(table)` or a `sql` template that SELECTs, rather than going through the code's own interface |
| `shared-state-in-test` | warning | a test that changes process-wide state: an environment variable, the working directory, the import path, a global default or a `global` |
| `filesystem-in-test` | warning | a test that reads or changes real files outside its own temporary directory |
| `network-in-test` | warning | a test that makes a real network request or connection |
| `database-in-test` | warning | a test that connects to a real database; in-memory databases are fine |
| `unmanaged-temp-in-test` | warning | a test that makes temporary files its framework doesn't clean up |
| `stdin-in-test` | warning | a test that reads what someone types, such as `input()`, `fmt.Scanln` or `prompt`, so it hangs in CI |
| `process-in-test` | warning | a test that starts a real process |
| `vague-test-name` | warning | a test name that doesn't say what behaviour it expects: `test_1`, `it("works")`, or a single word like `test_parse` (Go's `TestParse`, named after the function, is fine) |
| `opaque-check` | warning | a yes/no check of a comparison that fails without the values, such as `self.assertTrue(a == b)`, `expect(a === b).toBe(true)`, `assertTrue(a.equals(b))` or `try std.testing.expect(a == b)`, with the specific check to write instead |
| `broad-expected-error` | warning | a test that expects any error at all: `pytest.raises(Exception)`, `assertThrows(Exception.class, ...)`, a bare `toThrow()`, or `#[should_panic]` without `expected` |
| `skipped-test` | warning | a test turned off with no condition: a skip mark, `t.Skip()` as the test's own statement, `#[ignore]`, `@Disabled`, `it.skip`, or an expected failure that isn't strict |

**Names**

| Rule | Severity | Flags |
|---|---|---|
| `name-drift` | warning | one concept spelled several ways, such as `order_total` and `total_order`; not the same words written by convention, such as a class `FallbackModel` and its instance `fallback_model`, or a private `_now` beside `now`. Its fix names the spelling most definitions use |
| `duplicate-name` | warning | the same name defined more than once in one language and one domain or context, where another file could use either: not methods, nested functions, tests, or names private to their module |
| `forbidden-term` | warning | a name using a word `[vocabulary]` or its domain or context bans |
| `non-canonical-term` | warning | a name using an alias where the project has settled on another word, with the name respelled; `--fix` renames a name of two or more words in every checked file that writes it, unless the new name is already written somewhere |
| `term-without-type` | warning | a function whose name uses a word `[vocabulary.terms.<word>]` links to a `type`, but which uses neither it nor any type named for the word in its parameters, body or return, such as `countFindings` touching only a `Store`; only where the code names its types, by typing every parameter or using a linked type, so untyped code is left to `term-meaning` |
| `term-doc-mismatch` | warning | a type `[vocabulary.terms.<word>]` links to as its `type`, whose docstring's words differ from the word's `description`, spacing and comment markers aside; `--fix` rewrites a docstring of line comments to the description |
| `misplaced-test` | warning | a test in one domain or context whose subject lives in exactly one other |
| `vocabulary-conflict` | error | a vocabulary that contradicts itself: a word both banned and canonical, an alias mapped two ways, or two domains or contexts with nearly the same name |

**Semantic** (with `--semantic`; see [Comparing meanings with `--semantic`](https://benomahony.github.io/zanity/guide/#comparing-meanings-with---semantic))

| Rule | Severity | Flags |
|---|---|---|
| `near-synonym` | warning | names that mean the same thing in unrelated words, such as `fetch_order` and `retrieve_purchase` |
| `context-outlier` | information | a name that reads like another bounded context's vocabulary |
| `semantic-coupling` | information | a function body that does what one in another file does, in different code |
| `intent-mismatch` | warning | a function whose name, docstring and body disagree, saying which one |
| `term-meaning` | information | a function that uses a word the project describes in another sense |

**Project files** (build, lint, type-check, test and CI configuration: `pyproject.toml`, `tsconfig.json`, `Cargo.toml`, `.github/workflows/*.yml` and others, checked as text)

| Rule | Severity | Flags |
|---|---|---|
| `relaxed-check` | warning | a setting that lets a check pass when it should fail: `continue-on-error: true`, `\|\| true`, `--exit-zero`, `allow_failure: true`, `strict = false`, `ignore_missing_imports = true`, `"skipLibCheck": true` and the like; in source, a comment such as `# noqa`, `// eslint-disable` or `//nolint`, or an attribute or pragma such as `#[allow(...)]`, `@SuppressWarnings` or `#pragma warning disable` |
| `ungated-release` | error | a GitHub Actions job that publishes a release or package (`gh release create`, `npm publish`, `cargo publish`, `uv publish`, `softprops/action-gh-release`, `pypa/gh-action-pypi-publish` and the like) without needing a job that runs the tests, without running them first itself, or with an `if: always()` that lets it run after they fail |
| `ungated-deployment` | error | a GitHub Actions job that deploys (`kubectl apply`, `helm upgrade`, `terraform apply`, `actions/deploy-pages` and the like, or any job in a `production` or `prod` environment) without needing a job that runs the tests, without running them first itself, or with an `if: always()` that lets it run after they fail |
| `weakened-check` | warning | any other setting line that weakens a check; needs `--infer` |
| `unscheduled-analysis` | warning | project files that run no strict static analyser on every change, or daily, with zero warnings allowed; needs `--infer` |

**Error messages**

| Rule | Severity | Flags |
|---|---|---|
| `vague-error` | warning | a message too vague to find the problem |
| `cryptic-error` | warning | a message that is only a code or an internal name |
| `unconstructive-error` | warning | a message that does not say how to fix the problem |
| `misleading-error` | *production* | a message that describes a different failure; needs `--infer` |

**Hazards** (each traces to an entry in the engineering error catalogue in `catalogue/`)

`constant-condition`, `float-equality`, `discarded-comparison`, `unreachable-code`, `generic-catch`, `generic-throw`, `debug-leftover`, `hardcoded-secret`, `return-in-finally`, `identity-comparison`, `precedence-trap`, `switch-fallthrough`, `missing-default`, `no-effect-statement`, `tls-verification-disabled`, `weak-hash`, `unsafe-deserialization`, `shell-command`, `sql-built-from-strings`, `secret-in-log`, `wall-clock-duration` and `unawaited-call`.

**Tracing** (OpenTelemetry's API in Python, Go, TypeScript, JavaScript and Java, including `@WithSpan`, .NET's `ActivitySource`, Rust's `tracing` crate and `opentelemetry` tracer, Honeycomb's Go Beeline, Swift's `swift-distributed-tracing`, opentelemetry-lua's `tracer:start` and a Zig tracer's `startSpan`; other tracing libraries are entries in `languages/tables.zon`)

| Rule | Severity | Flags |
|---|---|---|
| `unended-span` | warning | a span started by hand, such as with `start_span`, `startSpan`, `startActiveSpan` or Go's `tracer.Start`, that the function never ends; not one in a `with` block, returned, or stored on an object |
| `dynamic-span-name` | warning | a span named with text built at runtime, such as an f-string, a template string, `fmt.Sprintf`, `"\(id)"` or `std.fmt.allocPrint`, so each value makes a new span name |
| `discarded-span-context` | warning | a Go span start whose context is thrown away, as in `_, span := tracer.Start(ctx, name)`, so later spans are not its children |
| `untraced-entry-point` | warning | a project that gets a tracer or starts spans but registers no instrumentation for its web framework, while some request handlers start no span; reported once per language, where tracing is set up, naming the handlers. Instrumentation such as `FastAPIInstrumentor`, `otelhttp.NewHandler`, `registerInstrumentations` or Vapor's `TracingMiddleware`; handlers are functions under a route decorator, annotation or attribute such as `@app.get(...)`, `@GetMapping`, `[HttpGet]` or `#[get]`, or passed inline or by name to a route such as `app.get("/orders", handler)`, `mux.HandleFunc`, `app.MapGet`, axum's `.route("/orders", get(handler))`, `app:get` or `router.get`; instrumentation attached outside the code, such as the Java agent in a Dockerfile, `opentelemetry-instrument`, Node's auto-instrumentations register hook, .NET auto-instrumentation or the OpenTelemetry Operator's inject annotation in a project file, counts too |

`parse-error` reports a file tree-sitter could not fully parse; the other rules still run on what it recovered.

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

`zig build bench` times `zanity check --rules all` end to end on Zig's standard library, cold, with a private store deleted before every run, and warm, reusing it, beside the fastest this machine could parse the same files. Point it at a large codebase with `-Dcorpus`, or run the Bench workflow from the Actions tab, which times the latest commit of a large codebase in each language zanity checks (django, vscode, webpack, kubernetes, rust-analyzer, spring-framework, roslyn, swift-syntax, neovim and zig) and puts the timings in the run's summary:

```sh
git clone --depth 1 https://github.com/kubernetes/kubernetes /tmp/kubernetes
zig build bench -Dcorpus=/tmp/kubernetes
```

It keeps the fastest of three runs of each. Cold means zanity's cache is empty, not the operating system's: the corpus is read once before any timing, so files are already in memory.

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

Every commit that passes CI on `main` is released automatically, one patch version up from the latest release: the workflow builds each platform on its own runner with `zig build release -Dplatform=<platform> -Dversion=<version>` and publishes the binaries as a GitHub release, tagging that commit. To raise the minor or major version instead, run the release workflow by hand:

```sh
gh workflow run release -f bump=minor   # or bump=major
```

`zig build release` works locally too; the binaries land in `zig-out/release/` and report themselves as `zanity dev` unless you pass `-Dversion`.

## Licence

zanity is MIT licensed; see `LICENSE`. Grammars and nvim-treesitter queries keep their own licences, alongside them in `languages/`. The CWE data in `catalogue/` is © The MITRE Corporation.
