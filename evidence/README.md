# Public rule evidence

The pull-request check is offline. New canonical rule IDs need a reviewed
public occurrence linked to a golden that reproduces the finding. Record
the original source commit and line in `evidence/wild/`. If the public fix
is available, link a negative golden that preserves it. Existing rule variants
should also record their evidence; the gate detects new IDs, not changed
detectors. Historical records document how earlier evidence was collected.

## One-off Stack v3 backfill

Zanity v0.7.20 checked 42,019 of 42,042 repository snapshots from shards
`00000` and `00001` of the pinned [Stack v3 training dataset](https://huggingface.co/datasets/HuggingFaceCode/stack-v3-train/tree/159792e76c98d74843d3be3fb003aad925e3a8f0/data).
Seventeen snapshots were excluded and six returned analyzer errors. The run
restored 467,703 files, not all of which were analyzed, and 142 rule IDs
reported findings. The corpus is a dated, filtered snapshot, not live GitHub.
These are detector findings, not confirmed defects. A zero does not establish
rarity without knowing how much eligible code a rule saw.

The backfill is not a CI job. The pull-request gate checks the evidence already
in the repository and does not download code or rerun the corpus.
