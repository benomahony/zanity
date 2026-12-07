"""Check the profile build against a normal build on a real long-file and wide-scope fixture.

Run with the regular and profiling Zanities (paths printed by `zig build --verbose`).
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
RULES = "long-file,wide-scope"


def check(exe: Path, work: Path, rules: str, mode: str) -> subprocess.CompletedProcess[str]:
    """Get diagnostics, not their timing, using an empty private store on every call."""
    assert exe.is_file(), f"no benchmark executable at {exe}"
    args = [str(exe), "check", "--no-color", "--quiet", "--plain", "--rules", rules, "fixture.zig"]
    with tempfile.TemporaryDirectory(dir=work) as temp:
        store = Path(temp) / "cold.sqlite"
        env = {**os.environ, "ZANITY_STORE": str(store), "ZANITY_BENCH_PROFILE": mode}
        completed = subprocess.run(args, env=env, cwd=work, capture_output=True, text=True)
    assert completed.returncode in (0, 1), completed.stderr
    return completed


def verify(regular: Path, profiled: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="zanity-profile-fixture-") as temp:
        work = Path(temp)
        scope = (ROOT / "tests/golden/power_of_ten/scope_zig.zig").read_text()
        # Use code, not comments or blank lines: long-file counts code lines.
        declarations = "".join(f"const number_{i} = {i};\n" for i in range(401))
        (work / "fixture.zig").write_text(scope + "\n" + declarations)
        plain = check(regular, work, RULES, "direct")
        resting = check(profiled, work, RULES, "disabled")
        active = check(profiled, work, RULES, "direct")
        assert plain.stdout == resting.stdout == active.stdout, active.stdout
        assert "BENCH_WORKER" not in plain.stderr + resting.stderr, (plain.stderr, resting.stderr)
        assert "BENCH_PHASE long_file" in active.stderr and "BENCH_PHASE wide_scope" in active.stderr, active.stderr
        findings = plain.stdout.splitlines(keepends=True)
        assert sum('rule="long-file"' in line for line in findings) == 1, findings
        assert any('rule="wide-scope"' in line for line in findings), findings
        for kept, removed in (("wide-scope", "long-file"), ("long-file", "wide-scope")):
            rerun = check(profiled, work, kept, "disabled")
            marker = f'rule="{removed}"'
            expected = "".join(line for line in findings if marker not in line)
            assert rerun.stdout == expected, f"dropping {removed}: got {rerun.stdout!r}, expected {expected!r}"
    print("Rule profiling preserves diagnostics; disabling each rule removes only its own findings.")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(f"usage: {sys.argv[0]} /path/to/regular/zanity /path/to/profile/zanity")
    verify(*(Path(arg).resolve(strict=True) for arg in sys.argv[1:]))
