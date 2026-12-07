# Public rule evidence

Search GitHub for the **problem shape**, not the Zanity rule name or a fixed set of repositories. Use code search to find current examples, and commit search to find real fixes and the code before them. [GitHub's search limits](https://docs.github.com/en/rest/search/search) apply: a ranked candidate page is not a prevalence estimate.

- `python3 -m evidence.github_discovery --rule cyclic-import` searches public GitHub using checked-in recipes. Set `GH_TOKEN` to use authenticated code search. Results are candidate links, not confirmed occurrences.
- Review the primary source. Count distinct occurrences, excluding fixtures, mirrors and intentional uses. Record the query, the number of candidates actually reviewed, and each confirmed occurrence's commit and line. Keep no-match audits scoped; missing evidence is not proof of absence.
- Distil the original failure into a positive golden. Where a public fix exists, include a negative control that preserves the fix. Link both from the evidence record. Replay only the Zanity detector, not downloaded project code. Whole-repository scans are optional verification, never the discovery step.
- `python3 -m evidence.github_discovery --backfill` lists every canonical rule and its evidence status. A local corpus replay alone does not move a rule out of “not searched”.

The Rule evidence workflow searches on pull requests that add canonical rule IDs and requires a reviewed public example linked to a golden. It also supports an on-demand search by rule ID for backfill. Neither path runs Bench. Existing variants added to an existing ID should get their own evidence record, even though the new-ID check cannot infer that a detector changed.
