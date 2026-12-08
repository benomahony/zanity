# Public rule evidence

The pull-request check is offline. New canonical rule IDs need a reviewed
public occurrence linked to a golden that reproduces the finding. Record
the original source commit and line in `evidence/wild/`. If the public fix
is available, link a negative golden that preserves it. Existing rule variants
should also record their evidence; the gate detects new IDs, not changed
detectors. Historical records document how earlier evidence was collected.

## Backfill existing rules with Zanity

Dispatch **Rule evidence** with a shard index, SHA256 and row range. It scans all
applicable deterministic rules with the released Zanity binary, preserving
repository boundaries and original file paths. The control for newly added
rules stays separate. To run locally:

```sh
python3 -m pip install pyarrow==21.0.0
python3 -m evidence.stack_backfill /path/to/zanity train-00000.parquet \
  --offset 0 --limit 10000 --out repositories.jsonl
```

The inputs are the [Stack v3 training snapshots](https://huggingface.co/datasets/HuggingFaceCode/stack-v3-train/tree/159792e76c98d74843d3be3fb003aad925e3a8f0/data),
not a live GitHub index or complete checkouts. Use disjoint row ranges and
deduplicate repository/commit pairs across shards. Run another range using
the same input checksums and an unused receipt path; the output never
overwrites an existing receipt. Artifacts contain aggregate finding counts
and scope, not source text. Missing content, resource exclusions and analyzer
failures are not zero findings. Restored file count is not analyzed file
count. Findings are detector signals, not confirmed bugs.
