"""Replay the scoped Python discovery pass for hollow-test/uninvoked-callback."""
import argparse
import ast
from concurrent.futures import ThreadPoolExecutor
import io
import json
from pathlib import Path
import re
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parent
RECORD = ROOT / "wild" / "hollow-test.uninvoked-callback.json"
FUNCTIONS = (ast.FunctionDef, ast.AsyncFunctionDef)


def fetch(url):
    """Fetch a public snapshot without extracting or executing its files."""
    assert url.startswith(("https://api.github.com/", "https://codeload.github.com/")), url
    raw = subprocess.check_output(["curl", "-fsSL", "--max-time", "60", url], stderr=subprocess.PIPE)
    assert raw, f"Empty download: {url}"
    return raw


def candidate_tests(tree):
    """Find conventional top-level tests and methods under test classes."""
    assert isinstance(tree, ast.Module), type(tree)
    assert tree.body is not None, "AST needs a statement list"
    for node in tree.body:
        match node:
            case ast.FunctionDef(name=name) | ast.AsyncFunctionDef(name=name) if name.startswith("test_"):
                yield node
            case ast.ClassDef(name=name, bases=bases, body=body):
                if name.startswith("Test") or any(ast.unparse(base).endswith("TestCase") for base in bases):
                    yield from (m for m in body if isinstance(m, FUNCTIONS) and m.name.startswith("test_"))
            case _:
                continue


def nested_assertion(helper):
    """Match an undecorated, zero-argument helper whose entire body is an assert."""
    assert isinstance(helper, ast.stmt), type(helper)
    if not isinstance(helper, FUNCTIONS):
        return False
    body, args = helper.body, helper.args
    assert body, f"{helper.name} has no body"
    return (
        not helper.decorator_list
        and len(body) == 1
        and isinstance(body[0], ast.Assert)
        and not any((args.posonlyargs, args.args, args.vararg, args.kwonlyargs, args.kwarg))
    )


def evidence_from_test(test, repo, sha, path):
    """Find candidate source spans and keep the exact and broader shapes separate."""
    assert isinstance(test, FUNCTIONS), type(test)
    assert test.end_lineno and test.end_lineno >= test.lineno, test.name
    for helper in test.body:
        if not nested_assertion(helper):
            continue
        name = helper.name
        if any(isinstance(node, ast.Name) and node.id == name for sibling in test.body if sibling is not helper for node in ast.walk(sibling)):
            continue
        yield (
            "exact" if len(test.body) == 1 else "broader",
            f"https://github.com/{repo}/blob/{sha}/{path}#L{test.lineno}-L{test.end_lineno}",
        )


def read_candidate_files(archive):
    """Read conventional test files inside the archive without extracting anything."""
    assert archive.mode == "r", archive.mode
    for member in archive:
        name = member.name
        if not member.isfile() or member.size > 2_000_000:
            continue
        path = name.split("/", 1)[-1]
        leaf = path.rsplit("/", 1)[-1]
        if not (leaf.endswith(".py") and (leaf.startswith("test_") or leaf.endswith("_test.py") or leaf == "tests.py")):
            continue
        data = archive.extractfile(member)
        assert data is not None, f"Could not read {path} from the source archive"
        yield path, data.read()


def scan(snapshot):
    """Search one pinned public source tree and report the size of the search."""
    repo, sha = snapshot["repo"], snapshot["sha"]
    assert re.fullmatch(r"[\w.-]+/[\w.-]+", repo), repo
    assert re.fullmatch(r"[a-f0-9]{40}", sha), sha
    raw = fetch(f"https://codeload.github.com/{repo}/tar.gz/{sha}")
    out = {"repo": repo, "sha": sha, "test_files": 0, "tests": 0, "parse_errors": 0, "exact": [], "broader": []}
    with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
        for path, source in read_candidate_files(archive):
            out["test_files"] += 1
            try:
                tree = ast.parse(source, filename=path)
            except (SyntaxError, ValueError):
                out["parse_errors"] += 1
                continue
            for test in candidate_tests(tree):
                out["tests"] += 1
                for kind, link in evidence_from_test(test, repo, sha, path):
                    out[kind].append(link)
    return out


def main():
    """Print replay results; --check also checks every pinned count."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    options = parser.parse_args()
    search = json.loads(RECORD.read_text())["searches"][-1]
    assert search["method"] == "python-uninvoked-callback-v1", search["method"]
    snapshots = search["snapshots"]
    assert snapshots, f"No pinned repositories in {RECORD}"
    with ThreadPoolExecutor(max_workers=4) as pool:
        for expected, actual in zip(snapshots, pool.map(scan, snapshots), strict=True):
            print(json.dumps(actual), flush=True)
            if options.check:
                actual["exact_matches"] = len(actual["exact"])
                actual["near_matches"] = len(actual["broader"])
                assert expected == {key: actual[key] for key in expected}, (expected, actual)


if __name__ == "__main__":
    main()
