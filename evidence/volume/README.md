# Measuring rule volume

This is an initial measurement of detector output, not a count of verified defects or an estimate for all GitHub. It is separate from the pinned examples and from Bench.

- Population: unique public repository IDs observed in the listed UTC [GH Archive](https://www.gharchive.org/) windows. Repository order is the ascending SHA-256 of `seed:repository_id`; the first 96 are selected before inspecting any code.
- Input: each selected repository's default-branch commit was pinned at scan time. The receipt records the pin when it could be resolved. Only regular files in the whole pinned checkout were eligible; the detector uses its normal source and ignore filters. The project's own `zanity.toml` was not used.
- Measurement: `zanity check . --rules sleep-in-test,equals-without-hashcode,opaque-check --json`. Within each repository, count unique rule, relative path and line combinations. This is deliberately source-line volume, not a count of individual calls on the same line.
- Limits: stop and record the whole checkout as unavailable rather than sample its files. The pilot capped archives at 30 MiB compressed, 128 MiB extracted and 25,000 regular files. Twenty of the 96 draws could not be scanned (17 archive size limits, 3 unavailable default revisions). Unavailable is not zero, and the fractions among checked repositories do not correct for missing large checkouts.

[The pilot receipt](active-public-pilot.json) records every draw and its result. It is the data source of the generated rules reference. A zero count is zero flagged lines for that check in this cohort, not proof of absence. Only three offline rules were run here; other rules have no measurement.
