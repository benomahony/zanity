"""Run the existing deterministic Zanity CLI on repository-grouped Stack v3 rows."""
import argparse
from collections import Counter
import json
import os
from pathlib import Path, PurePosixPath
import subprocess
import tempfile
import time

from pyarrow.parquet import ParquetFile

CONFIGS = {"zanity.toml", "zanity.yaml", "zanity.yml"}


def materialize(root, files):
    assert root.is_dir() and not any(root.iterdir()), root
    assert files, "empty repositories must be excluded before materializing"
    seen = set()
    written = Counter()
    for f in files:
        name = f["file_path"]
        if not name or "\\" in name or "\x00" in name:
            written["unsafe_path"] += 1
            continue
        relative = PurePosixPath(name)
        if relative.is_absolute() or not relative.parts or ".." in relative.parts or ".git" in relative.parts:
            written["unsafe_path"] += 1
            continue
        if relative.name in CONFIGS:
            written["untrusted_config_excluded"] += 1
            continue
        content = f["content"]
        if not isinstance(content, str):
            written["no_content"] += 1
            continue
        target = root.joinpath(*relative.parts)
        if target in seen:
            written["duplicate_path"] += 1
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        seen.add(target)
        written["materialized"] += 1
        written["decoded_bytes"] += len(content.encode("utf-8"))
    assert written["materialized"] == len(seen), written
    return written


def evaluate(binary, root):
    assert binary.is_absolute(), binary
    assert root.is_dir(), root
    # Never run repository-supplied config, inference, semantic, or fixes during this scan.
    (root / "zanity.toml").write_text("# Isolated deterministic benchmark configuration.\n")
    env = {"PATH": os.defpath, "HOME": str(root.parent),
           "ZANITY_STORE": str(root.parent / "store.sqlite")}
    result = subprocess.run([str(binary), "check", ".", "--production", "--statistics", "--json"],
                            cwd=root, env=env, capture_output=True, text=True, timeout=45)
    if result.returncode not in (0, 1):
        raise RuntimeError(f"Zanity exited {result.returncode}")
    findings = json.loads(result.stdout)
    assert isinstance(findings, list), f"expected a list of rule counts, got {type(findings).__name__}"
    return findings


def repositories(source, start, limit):
    """Stream physical rows in order, skipping whole row groups before the resume point."""
    assert source.is_file(), source
    assert start >= 0 and limit > 0, (start, limit)
    end = start + limit
    with ParquetFile(source) as shard:
        if end > shard.metadata.num_rows:
            raise ValueError(f"requested rows {start}:{end} exceed this shard's {shard.metadata.num_rows} rows")
        pos = 0
        groups = []
        for group in range(shard.num_row_groups):
            size = shard.metadata.row_group(group).num_rows
            if pos + size > start and pos < end:
                groups.append(group)
            pos += size
        pos = sum(shard.metadata.row_group(group).num_rows for group in range(groups[0]))
        for batch in shard.iter_batches(batch_size=16, row_groups=groups, use_threads=False,
                                        columns=["repo_path", "commit_id", "files"]):
            lo, hi = max(start - pos, 0), min(end - pos, batch.num_rows)
            pos += batch.num_rows
            if lo < hi:
                rows = zip(*batch.slice(lo, hi - lo).columns, strict=True)
                yield from ((repo.as_py(), commit.as_py(), files) for repo, commit, files in rows)
            if pos >= end:
                break


def scan_repository(binary, files):
    """Return counts only, or an explicit exclusion or failure."""
    assert binary.is_absolute(), binary
    if not files.is_valid or len(files) == 0:
        return {"excluded": "no_files"}
    if len(files) > 2000:
        return {"excluded": "resource_bound"}
    files = files.as_py()
    assert files, "a nonempty parquet list must decode to a nonempty list"
    if sum((f["size_bytes"] or 0) for f in files) > 32_000_000:
        return {"excluded": "resource_bound"}
    try:
        with tempfile.TemporaryDirectory(prefix="zanity-stack-repo-") as d:
            root = Path(d) / "repo"
            root.mkdir()
            scope = materialize(root, files)
            if not scope["materialized"]:
                return {"excluded": "no_materialized_files", "scope": scope}
            return {"rules": evaluate(binary, root), "scope": scope}
    except (OSError, RuntimeError, subprocess.TimeoutExpired, ValueError, KeyError) as exc:
        return {"failure": type(exc).__name__}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("binary", type=Path)
    p.add_argument("parquet", type=Path)
    p.add_argument("--limit", required=True, type=int)
    p.add_argument("--offset", type=int, default=0)
    p.add_argument("--out", required=True, type=Path)
    args = p.parse_args()
    if args.offset < 0 or args.limit <= 0:
        p.error("--offset must be nonnegative and --limit must be positive")
    binary = args.binary.resolve(strict=True)
    assert binary.is_file(), binary
    start = time.monotonic()
    totals, rules = Counter(), Counter()
    with args.out.open("x", buffering=1) as out:
        for repo, commit, files in repositories(args.parquet, args.offset, args.limit):
            row = scan_repository(binary, files)
            out.write(json.dumps({"repo": repo, "commit": commit, **row}) + "\n")
            totals.update(row.get("scope", {}))
            if "rules" in row:
                totals["checked"] += 1
                for finding in row["rules"]:
                    rules[finding["rule"]] += finding["findings"]
            else:
                totals[row.get("excluded", "failed")] += 1
    totals["rows"] = totals["checked"] + totals["failed"] + totals["resource_bound"] + totals["no_files"] + totals["no_materialized_files"]
    assert totals["rows"] == args.limit, totals
    print(json.dumps({"scope": "partial redacted Stack v3 snapshots; original relative file paths preserved; original configuration excluded", "input": args.parquet.name, "offset": args.offset, "limit": args.limit, "elapsed_seconds": round(time.monotonic() - start, 3), "totals": dict(totals), "rules": dict(rules)}))


if __name__ == "__main__":
    main()
