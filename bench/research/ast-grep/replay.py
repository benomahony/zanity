"""Research replay only; this does not install or add rules to Zanity."""

import hashlib
import json
import os
import re
import resource
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.request import urlopen

MANIFEST = json.loads(Path(__file__).with_name("manifest.json").read_text())
LANGUAGES = {"kong": "lua", "warehouse": "python", "types": "typescript", "airflow": "python", "qdrant": "rust", "headers": "python"}
SAMPLES = {
    "headers": {
        "tests/openapi/positive.py": 'requests.get(endpoint)\n',
        "tests/openapi/control.py": 'requests.get(endpoint, headers=qdrant_host_headers())\n',
        "tests/openapi/near_miss.py": 'requests.get(endpoint, headers={"X-Label": "qdrant_host_headers"})\n',
        "tests/openapi/mutated.py": 'other = requests; other.get(endpoint)\n',
    },
    "kong": {
        "kong/positive.lua": 'ngx.log(ngx.WARN, "value=" .. field)\n',
        "kong/control.lua": 'ngx.log(ngx.WARN, "left" .. "right")\n',
        "kong/near_miss.lua": 'local ngx = { log = emit }; ngx.log(level, "value=" .. field)\n',
        "kong/mutated.lua": 'ngx.log(ngx.WARN, "value=", field)\n',
    },
    "warehouse": {
        "positive.py": 'from sqlalchemy.orm import relationship\nchild = relationship("Item", backref="owner")\n',
        "control.py": 'from sqlalchemy.orm import relationship\nchild = relationship("Item", back_populates="owner")\n',
        "near_miss.py": 'from custom_orm import relationship\nchild = relationship("Item", backref="owner")\n',
        "mutated.py": 'from sqlalchemy.orm import relationship as link\nchild = link("Item", backref="owner")\n',
    },
    "types": {
        "positive.ts": 'interface Item { id: number }\nconst item = input as unknown as Item;\n',
        "control.ts": 'const label = "key" as const as const;\n',
        "near_miss.ts": 'const item = { id: 1 } as { id: number } as { id: number };\n',
        "mutated.ts": 'const item = input as unknown;\n',
    },
    "airflow": {
        "aws/positive.py": 'import httpx as requests\n',
        "aws/control.py": 'import httpx2 as requests\n',
        "airbyte/near_miss.py": 'import httpx\n',
        "aws/mutated.py": 'from httpx._types import RequestData\n',
    },
    "qdrant": {
        "positive.rs": 'trait Search { fn read_batch(&self) -> u32 { 4 } }\n',
        "control.rs": 'trait Search { fn read_batch(&self) -> u32; }\n',
        "near_miss.rs": 'trait PortableReader { fn read_batch(&self) -> u32 { 4 } }\n',
        "mutated.rs": 'trait UniversalReader { fn read_batch(&self) -> u32 { 4 } }\n',
    },
}


def pinned(entry):
    ref, digest = entry["ref"], entry["sha256"]
    assert re.fullmatch(r"[0-9a-f]{40}", ref), f"expected a fixed Git commit, got {ref!r}"
    assert re.fullmatch(r"[0-9a-f]{64}", digest), f"expected a SHA-256 digest, got {digest!r}"
    url = "https://raw.githubusercontent.com/{repo}/{ref}/{path}".format(**entry)
    with urlopen(url, timeout=20) as response:
        content = response.read()
    actual = hashlib.sha256(content).hexdigest()
    if actual != digest:
        raise ValueError(f"{url}: SHA-256 {actual} does not match {digest}")
    return content


def put(directory, name, content):
    relative = Path(name)
    assert not relative.is_absolute(), f"fixture path {name!r} must be relative"
    target = (directory / relative).resolve()
    assert target.is_relative_to(directory.resolve()), f"fixture path {name!r} escapes {directory}"
    target.parent.mkdir(parents=True, exist_ok=True)
    written = target.write_bytes(content)
    assert written == len(content), f"{target}: wrote {written} bytes, expected {len(content)}"


def scan(executable, config, cwd, expected):
    expected_files, expected_rules = expected
    assert cwd.is_dir(), f"{cwd}: a scan needs a corpus directory"
    assert config.is_file(), f"{config}: a scan needs its pinned rule configuration"
    before = resource.getrusage(resource.RUSAGE_CHILDREN)
    command = [executable, "scan", "--config", str(config), "--json=compact", "--inspect", "summary", "--threads", "1", "."]
    result = subprocess.run(command, cwd=cwd, text=True, capture_output=True, check=False)
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    if result.returncode not in (0, 1):
        raise RuntimeError(f"{command}: {result.stderr}")
    files = re.search(r"scannedFileCount=(\d+)", result.stderr)
    rules = re.search(r"effectiveRuleCount=(\d+)", result.stderr)
    if not files or int(files[1]) != expected_files or not rules or int(rules[1]) != expected_rules:
        raise RuntimeError(f"unexpected files/rules for {cwd}: {result.stderr}")
    findings = json.loads(result.stdout or "[]")
    difference = after.ru_utime + after.ru_stime - before.ru_utime - before.ru_stime
    assert isinstance(findings, list), f"expected a JSON array from {executable}, got {type(findings)}"
    return findings, round(1000 * difference, 3)


def current_findings(executable, cwd, store):
    assert cwd.is_dir(), f"{cwd}: an overlap check needs a corpus folder"
    assert store.parent.is_dir(), f"{store}: the analysis store needs a writable parent"
    result = subprocess.run(
        [executable, "check", "--rules", "all", "--json", "."], cwd=cwd,
        env={**os.environ, "ZANITY_STORE": str(store)}, text=True, capture_output=True, check=False,
    )
    if result.returncode not in (0, 1):
        raise RuntimeError(result.stderr)
    rows = json.loads(result.stdout or "[]")
    assert isinstance(rows, list), f"expected Zanity JSON rows from {cwd}, got {type(rows)}"
    return [{key: row[key] for key in ("path", "line", "rule")} for row in rows]


def paired_cpu(executable, configs, corpus, count):
    baseline, candidate = configs
    assert baseline != candidate, f"need different configurations, got {configs}"
    assert count > 0, f"{corpus}: at least one source file must be scanned"
    pairs = []
    first_findings = None
    for i in range(6):
        modes = (baseline, candidate) if i % 2 == 0 else (candidate, baseline)
        measurements = {
            mode: scan(executable, mode, corpus, (count, 1 if mode == baseline else 2))
            for mode in modes
        }
        reference, reference_cpu = measurements[baseline]
        findings, cpu = measurements[candidate]
        if reference:
            raise RuntimeError(f"the control rule unexpectedly matched in {corpus}")
        if first_findings is None:
            first_findings = findings
        elif findings != first_findings:
            raise RuntimeError(f"candidate results changed between repeats at {corpus}")
        pairs.append(round(cpu - reference_cpu, 3))
    return pairs, first_findings


def replay(executables, name, info, directory):
    executable, zanity = executables
    corpus_count = len(info["corpus"])
    assert corpus_count > 0, f"{name}: cannot measure a rule on an empty corpus"
    assert name in SAMPLES, f"{name}: every candidate needs an authored control set"
    baseline = directory / "baseline" / "sgconfig.yml"
    candidate = directory / "candidate" / "sgconfig.yml"
    corpus = directory / "corpus"
    synthetic = directory / "synthetic"
    control = (
        f"id: zanity-research-control\nlanguage: {LANGUAGES[name]}\nseverity: warning\n"
        "message: Control that should not match any input\nrule:\n"
        "  pattern: __zanity_research_no_input_has_this_name\n"
    ).encode()
    for config in (baseline, candidate):
        put(config.parent, config.name, b"ruleDirs: [rules]\n")
        put(config.parent, "rules/control.yml", control)
    rule = pinned(info["rule"])
    pinned(info["license"])
    put(candidate.parent, "rules/upstream.yml", rule)
    size = 0
    for entry in info["corpus"]:
        content = pinned(entry)
        size += len(content)
        path = entry["path"].removeprefix("providers/") if name == "airflow" else entry["path"]
        put(corpus, path, content)
    for path, content in SAMPLES[name].items():
        put(synthetic, path, content.encode())

    fixture = info["fixture"]
    if fixture:
        put(directory, "fixtures/upstream-test.yml", pinned(fixture))
        subprocess.run([executable, "test", "--color", "never", "--skip-snapshot-tests",
                        "--config", str(candidate), "--test-dir", str(directory / "fixtures")],
                       cwd=directory, check=True, stdout=sys.stderr)
    checks, _ = scan(executable, candidate, synthetic, (len(SAMPLES[name]), 2))
    pairs, findings = paired_cpu(executable, (baseline, candidate), corpus, corpus_count)
    observed = {
        "bytes": size,
        "synthetic_hits": sorted({Path(hit["file"]).name for hit in checks}),
        "corpus_hits": [hit["file"] for hit in findings],
        "paired_cpu_delta_ms": pairs,
        "median_cpu_delta_ms": round(statistics.median(pairs), 3),
    }
    if zanity:
        observed["existing_zanity_findings"] = current_findings(zanity, synthetic, directory / "zanity.sqlite")
    return observed


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit("usage: replay.py /path/to/pinned/ast-grep [/path/to/baseline/zanity]")
    executable = str(Path(sys.argv[1]).resolve(strict=True))
    zanity = str(Path(sys.argv[2]).resolve(strict=True)) if len(sys.argv) == 3 else None
    version = subprocess.check_output([executable, "--version"], text=True).strip()
    if version != f"ast-grep {MANIFEST['ast_grep_version']}":
        raise ValueError(f"expected the manifest's pinned ast-grep version, found {version}")
    with tempfile.TemporaryDirectory(prefix="zanity-ast-grep-") as temp:
        root = Path(temp)
        results = {name: replay((executable, zanity), name, info, root / name) for name, info in MANIFEST["groups"].items()}
    assert results.keys() == MANIFEST["groups"].keys(), "every pinned candidate must appear in the results"
    assert all(result["paired_cpu_delta_ms"] for result in results.values()), "every group needs measured pairs"
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
