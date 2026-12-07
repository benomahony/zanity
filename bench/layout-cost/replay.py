"""Replay the pinned layout-cost samples on two already-built Linux executables."""

import argparse
import csv
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from collections.abc import Iterator
from pathlib import Path
from typing import TypedDict

HERE = Path(__file__).resolve().parent
PAIRS = 4
COLUMNS = ("language", "selection", "pair", "build", "phase", "cpu_ms", "wall_ms", "peak_mib", "finding_lines")


class Corpus(TypedDict):
    """The immutable input manifest for one source scope."""

    files: list[tuple[str, int, str]]
    raw_base: str | None
    tree_sha256: str


def materialize(corpus: Corpus, root: Path, zig_std: Path | None) -> None:
    """Read only the listed pinned files and verify each checksum and the subset checksum."""
    base = corpus["raw_base"]
    assert base is None or base.startswith("https://raw.githubusercontent.com/"), f"expected a GitHub raw source URL, got {base!r}"
    fingerprint = hashlib.sha256()
    for name, size, digest in corpus["files"]:
        relative = Path(name)
        assert not relative.is_absolute() and ".." not in relative.parts, f"invalid relative corpus path {name}"
        if base is None:
            assert zig_std is not None, "pass --zig-std pointing at the pinned Zig toolchain's lib/std directory"
            payload = (zig_std / relative).read_bytes()
        else:
            url = f"{base}/{urllib.parse.quote(name)}"
            with urllib.request.urlopen(url, timeout=30) as response:
                payload = response.read(size + 1)
        assert len(payload) == size and hashlib.sha256(payload).hexdigest() == digest, f"corpus mismatch: {name}"
        dest = root / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(payload)
        fingerprint.update(f"{name}\t{size}\t{digest}\n".encode())
    assert fingerprint.hexdigest() == corpus["tree_sha256"], "reconstructed subset did not match the recorded fingerprint"


def measure(binary: Path, corpus: Path, rules: str, store: Path) -> tuple[float, float, float, int]:
    """Measure elapsed time, child CPU and peak resident memory for one CLI invocation."""
    assert corpus.is_dir() and binary.is_file(), "pass an existing executable and prepared corpus"
    assert rules and store.is_absolute(), f"expected a rule selection and absolute SQLite path, got {rules!r}, {store}"
    argv = [str(binary), "check", ".", "--no-color", "--quiet", "--plain", "--rules", rules]
    with tempfile.TemporaryFile() as output:
        start = time.perf_counter()
        with subprocess.Popen(argv, cwd=corpus, env={**os.environ, "ZANITY_STORE": str(store)}, stdout=output) as child:
            _, status, usage = os.wait4(child.pid, 0)
            child.returncode = os.waitstatus_to_exitcode(status)
        assert child.returncode in (0, 1), f"{binary} check failed with exit {child.returncode}"
        wall = 1000 * (time.perf_counter() - start)
        output.seek(0)
        cpu = 1000 * (usage.ru_utime + usage.ru_stime)
        return cpu, wall, usage.ru_maxrss / 1024, sum(1 for _ in output)


def paired_runs(
    source: Path, root: Path, builds: tuple[tuple[str, Path], ...], inherited: str
) -> Iterator[tuple[str | int | float, ...]]:
    """Yield both selections in alternating build order, freeing each store afterward."""
    assert len(builds) == 2, f"a pair needs two builds, got {len(builds)}"
    assert root.is_dir(), f"SQLite stores must go in an existing directory, got {root}"
    for mode, rules in (("inherited192", inherited), ("all", "all")):
        for pair in range(1, PAIRS + 1):
            order = builds if pair % 2 else builds[::-1]
            for side, binary in order:
                store = root / f"{mode}-{pair}-{side}.sqlite"
                for phase in ("cold", "warm"):
                    yield mode, pair, side, phase, *measure(binary, source, rules, store)
                for suffix in ("", "-wal", "-shm"):
                    Path(f"{store}{suffix}").unlink(missing_ok=True)


def main() -> None:
    """Prepare each pinned scope and measure inherited and all rules in paired order."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("old", type=Path)
    parser.add_argument("fixed", type=Path)
    parser.add_argument("--zig-std", type=Path)
    parser.add_argument("--language")
    args = parser.parse_args()
    assert sys.platform == "linux", "the recorded peak RSS conversion is for Linux"
    corpora: dict[str, Corpus] = json.loads((HERE / "corpora.json").read_text())
    inherited = (HERE / "inherited-rules.txt").read_text().strip()
    assert len(inherited.split(",")) == 192, "the shared selection must contain the historical 192 rules"
    assert args.language is None or args.language in corpora, f"unknown language {args.language}"
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(COLUMNS)
    builds = (("old", args.old.resolve()), ("fixed", args.fixed.resolve()))
    for language, corpus in corpora.items():
        if args.language is not None and args.language != language:
            continue
        with tempfile.TemporaryDirectory(prefix="layout-cost-") as work:
            root = Path(work)
            source = root / language
            materialize(corpus, source, args.zig_std)
            for row in paired_runs(source, root, builds, inherited):
                writer.writerow((language, *row))


if __name__ == "__main__":
    main()
