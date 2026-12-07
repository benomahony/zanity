# Layout-check cost on ten pinned source scopes

Measured cells: **20/20** (two selectors on each language).
Source: exact historical pre-layout `47bfa65f5cb8c0dc809bf5c4f6e179f996f23653` and a local exact composition `8a5db36f657d92ac7d2d4af185bb75c86b47c5ed` of #127 / #136 / #137 / #139 / #144.
#139 in the measured composition is c3c3c7d; the later hosted semantic-only rename/doc does not change the computation.
Both binaries use pinned Zig 0.17.0-dev.2338+b46a7f3a2, native ReleaseSafe and the same pinned C objects; each source used its own generated query analysis.
One pinned core per cell, four alternating pairs per cell, a separate cold SQLite store per process half, then one warm replay. CPU = process user+system; wall = elapsed; ranges are observed, not confidence intervals. Columns report fixed minus old.

This is not a reproduction of the old unpinned whole-repository GitHub Actions jobs. We use matched real source subsets on one machine, without semantic inference. The historical baseline lacks statistics mode, so both use the same plain output mode.
Pinned modern scopes other than Zig/Rust/Go/JavaScript are the first up to 24 direct matching-language files below 160,000 bytes, sorted by filename; their nested and out-of-sample files were deliberately not included. Zig uses selected standard library source from the pinned toolchain. The manifest records all file names, sizes and SHA-256 digests and the exact subset fingerprint.

| Language | Files | Source rev | Subset SHA-256 |
|---|---:|---|---|
| python | 9 | [`6627fe5101`](https://github.com/django/django/tree/6627fe5101667a292bc47f62f37edc49eb593207/django/forms) | `061059f50af661ba36b0f251b82535a7415214b327737eb27a48671cc1baf528` |
| typescript | 24 | [`ef044cd812`](https://github.com/microsoft/vscode/tree/ef044cd8129309a931d530fae2f3810ea2671c92/src/vs/base/common) | `144fd715bcee4594247e1094c3b60e0f7c456845e28046b26dd11347c8053c8c` |
| javascript | 34 | [`dcb5414869`](https://github.com/webpack/webpack/tree/dcb5414869c4d9b3fe4069d4fd7e5528d879ca33/lib/optimize) | `eed8c59b98ae1b957e17402f0a24d87b62f313c6443b7657edb80fdc5b35f832` |
| go | 26 | [`d576041686`](https://github.com/kubernetes/kubernetes/tree/d576041686e15799e3a81389c1164bc1bbff0df7/pkg/controller/deployment) | `b8df9073fb64b78ecf0319aa15c13c6853963139ad32b40d82cf66c329ea4064` |
| rust | 15 | [`ab4c80c6aa`](https://github.com/rust-lang/rust-analyzer/tree/ab4c80c6aaef780c7f046b53bf5ecb54be4715ea/crates/hir-def/src/expr_store) | `2f464a8ad10557a0df191aac9eeff6acd79a0633057eee6f69568d66b0cb0c9b` |
| java | 12 | [`2f596edabd`](https://github.com/spring-projects/spring-framework/tree/2f596edabdc036ccbcaed748b6a45fad2951b918/spring-web/src/main/java/org/springframework/web) | `91025a9fbcbc6563e22535fbb2a68f8f69ed67658addadf83dc8340018b06cce` |
| csharp | 21 | [`b1af1b7ed8`](https://github.com/dotnet/roslyn/tree/b1af1b7ed8a906bfeb989d4e35eebd438ed196e1/src/Compilers/CSharp/Portable/Parser) | `85658a07e2db54847f84983b60252e54795b1612e2d6d872b918cc0e228e36f1` |
| swift | 24 | [`0d10c43cdf`](https://github.com/swiftlang/swift-syntax/tree/0d10c43cdfbbf0554b32b7d37d58dd263dbc7d11/Sources/SwiftSyntax) | `29c9579c17b2693d49a0ac5ee69229ae1be5e72dc71363066b4c6653b85a12a9` |
| lua | 24 | [`3e038128f5`](https://github.com/neovim/neovim/tree/3e038128f52470d3d20ec0528ba6888d6d02a7ab/runtime/lua/vim) | `392ceed53d38ad840c0f731f51ef3e3ba718d258f2c495bda700d24615721853` |
| zig | 15 | [`b46a7f3a2`](https://codeberg.org/ziglang/zig/src/commit/b46a7f3a2/lib/std) | `3cce69dbd3730d674788781a20464400c8dc22c4b4aae0007e27cdeac4b0c236` |

| Language | Rules | Checked old/fixed | Findings old→fixed | Cold CPU ms | Warm CPU ms | Cold RSS MiB | Warm RSS MiB |
|---|---|---:|---:|---:|---:|---:|---:|
| python | inherited192 | 9/9 | 554→554 | +253.4 | -72.5 | -27.8 | -34.7 |
| python | all | 9/9 | 554→558 | +8.0 | -77.8 | -26.9 | -34.7 |
| typescript | inherited192 | 24/24 | 756→770 | +141.3 | -102.3 | -26.8 | -34.3 |
| typescript | all | 24/24 | 756→778 | +189.3 | -82.7 | -26.0 | -34.3 |
| javascript | inherited192 | 34/34 | 758→758 | +810.3 | -77.6 | -27.0 | -34.3 |
| javascript | all | 34/34 | 758→816 | +277.2 | -163.6 | -26.0 | -33.8 |
| go | inherited192 | 24/24 | 318→318 | -14.7 | -91.6 | -27.7 | -34.6 |
| go | all | 24/24 | 318→509 | +476.5 | -126.2 | -26.6 | -34.0 |
| rust | inherited192 | 15/15 | 895→843 | +103.2 | -93.4 | -25.6 | -35.3 |
| rust | all | 15/15 | 895→856 | +149.5 | -109.5 | -23.1 | -35.1 |
| java | inherited192 | 12/12 | 119→119 | -16.9 | -83.8 | -29.1 | -34.4 |
| java | all | 12/12 | 119→119 | +5.2 | -42.6 | -28.7 | -34.3 |
| csharp | inherited192 | 21/21 | 788→788 | +129.6 | -62.2 | -27.5 | -33.9 |
| csharp | all | 21/21 | 788→803 | +86.1 | -111.0 | -26.6 | -33.8 |
| swift | inherited192 | 24/24 | 342→342 | +112.8 | -80.2 | -28.0 | -34.5 |
| swift | all | 24/24 | 342→342 | +117.3 | -105.1 | -27.4 | -34.4 |
| lua | inherited192 | 24/24 | 801→801 | -126.9 | -109.6 | -26.9 | -33.9 |
| lua | all | 24/24 | 801→839 | -70.3 | -172.3 | -26.0 | -33.8 |
| zig | inherited192 | 15/15 | 2506→2511 | +3141.7 | -81.6 | -24.0 | -32.8 |
| zig | all | 15/15 | 2506→2519 | +3635.2 | -11.1 | -22.6 | -32.8 |

## Overall result

- 80 cold/warm pairs across 202 source files. Cold RSS median deltas -29.1 to -22.6 MiB; warm -35.3 to -32.8 MiB. Every observed RSS delta is negative.
- Warm CPU median improved in 20/20 cells (16 cells had all four paired results improve). Cold CPU median rose in 16/20 (5 above zero in all pairs).
- Largest cold increase: Zig standard-library sample, +3.14 s shared rules and +3.64 s all rules. Keep this broader cold difference visible; the historical comparison cannot identify its cause.

## Known misses / interpretation

- No sampled-input checking miss was reported by the CLI summaries. Whole repositories are outside scope by design.
- The two Go `OWNERS` metadata files are fingerprinted but correctly not analyzed. Both sides report 24 Go sources checked.
- Same inherited IDs do not promise identical findings across long-lived source revisions: detector precision and defaults changed. See counts and paired logs rather than attributing the entire historical delta to layout.
- This compares historical source with all fixes to date combined, not just one removed rule or just the changed heap. In the cold `all` run each build also executes many unrelated checks, including rules added between the source revisions; even the inherited selector can include unrelated implementation changes. The independent PR tests isolate which changes are behavior-preserving.
- Raw per-run CPU/wall/RSS and output counts are in [samples.csv](samples.csv). [rule-alone.csv](rule-alone.csv) reports inclusive single-rule costs, not exclusive instrumentation.

## Independent changes and the result they support

- [#127](https://github.com/benomahony/zanity/pull/127): skip disabled layout work. Keep Zig aggregate members/types when receiver checks need them; deleting them unconditionally lost three real HTTP findings. Separate configured real CLI tests prove the distinction.
- [#136](https://github.com/benomahony/zanity/pull/136) and [#139](https://github.com/benomahony/zanity/pull/139): remove repeated padding/member and invariant/mutation work. Paired Zig stress tests preserved all 400 padding and 7,040 invariant findings. Cold process CPU improved by 213 ms and 15.61 s at the median, respectively; not whole-repo speed claims. The padded-struct Bench invocation also confirmed 400/400 findings (2.176 s versus 2.575 s cold).
- [#137](https://github.com/benomahony/zanity/pull/137): retain owned-container clone evidence while suppressing unknown Rust clones. On pinned [rust-analyzer hir-def](https://github.com/rust-lang/rust-analyzer/tree/ab4c80c6aaef780c7f046b53bf5ecb54be4715ea/crates/hir-def/src), allocation-in-loop fell from 72 to 23 warnings, with unrelated findings unchanged. Some removals are proven false positives: [Name wraps interned Symbol](https://github.com/rust-lang/rust-analyzer/blob/ab4c80c6aaef780c7f046b53bf5ecb54be4715ea/crates/hir-expand/src/name.rs#L21) and [Symbol clone increments a reference count](https://github.com/rust-lang/rust-analyzer/blob/ab4c80c6aaef780c7f046b53bf5ecb54be4715ea/crates/intern/src/symbol.rs#L250-L260). This does not show none of the other clones allocate.
- Pinned [Kubernetes controller sources](https://github.com/kubernetes/kubernetes/tree/d576041686e15799e3a81389c1164bc1bbff0df7/pkg/controller) produced 2,211 structural pointer-collection warnings, 1,759 in tests. A pointer element type by itself does not establish heap scatter; the audit did not change Go findings.
- [#144](https://github.com/benomahony/zanity/pull/144): keep SQLite's 256 MiB capacity without pre-touching the heap. Same-current-source ReleaseSafe A/B saved 252–256 MiB resident memory in small Zig, Rust and Go checks with identical findings. A separate worker-reservation prototype did not materially change memory and was discarded.

The broad historical cold regressions above remain worth profiling, especially Zig. They are not explained by the sampled finding count or attributable to one rule. The ten-language scopes complement, not recreate, the original [shared-rule](https://github.com/benomahony/zanity/actions/runs/44869394625) and [all-rule](https://github.com/benomahony/zanity/actions/runs/44869397309) whole-repository runs. Their workflow cloned moving repository heads and the original corpus revisions were not recoverable from the public run records used here.

## Replay

Build the historical source at `47bfa65f5cb8c0dc809bf5c4f6e179f996f23653` and the fixed source with the same pinned compiler, architecture, backend and optimization. The fixed tree is `ae9f0655b226b6612e7d1a903e8f0fd1293dd1f0`: in a disposable worktree at `622925f5eef8624c40db20d139466939f3f0c27a`, fetch the five PR refs and merge these heads in order, verifying the tree with `git rev-parse HEAD^{tree}`:

| PR | Measured head |
|---|---|
| #127 | `4f6d18f666f967ba03f9588bbfaecbb456f1de1c` |
| #136 | `b2b3fb07d814356b27312b653bc6519565c1830e` |
| #137 | `b53dc69e933a5d7aaee3be3ee6b936f75091a215` |
| #139 | `c3c3c7ddc6e8e33ad3342b8794d6695949cf6217` |
| #144 | `992543322820ac126c85ffd70cb63bd364f446b8` |

For example, fetch a PR with `git fetch origin refs/pull/127/head`. Use its recorded head rather than a later head. The recorded tree predates #139's semantic-only name/doc correction.

The replay accepts two already-built binaries. It fetches the pinned scope into a temporary directory, verifies every file hash and the aggregate fingerprint, and emits rows with the same columns as [samples.csv](samples.csv). Zig source comes from the pinned toolchain, not the network:

```sh
taskset -c 2 python3 bench/layout-cost/replay.py /path/to/old/zanity /path/to/fixed/zanity --zig-std /path/to/pinned-zig/lib/std > samples.local.csv
```

Use any allowed dedicated CPU, or omit affinity if unavailable. Use `--language python` to replay just one language; non-Zig scopes do not require the Zig standard library. Do not compare absolute times from different machines or mix compiler backends.
