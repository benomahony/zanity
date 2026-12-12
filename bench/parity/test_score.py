import importlib
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
score = importlib.import_module("score")

FINDING = {"path": "a.py", "line": 1, "column": 5, "severity": "error", "rule": "assertion-density"}


def run(findings: list[dict], errors: int) -> str:
    return json.dumps({"findings": findings, "totals": {"errors": errors, "warnings": 0, "files": 1, "flagged": 1, "skipped": 0, "elapsed_ms": 3}}) + "\n"


class ZanityFindingsTest(unittest.TestCase):
    def test_a_run_gives_its_findings_not_its_keys(self) -> None:
        self.assertEqual(score.zanity_findings(run([FINDING, FINDING], 2)), [FINDING, FINDING])

    def test_a_clean_run_gives_no_findings(self) -> None:
        self.assertEqual(score.zanity_findings(run([], 0)), [])

    def test_a_page_may_show_fewer_findings_than_its_totals_count(self) -> None:
        self.assertEqual(score.zanity_findings(run([FINDING], 2)), [FINDING])

    def test_the_old_bare_array_is_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "not an object with findings and totals"):
            score.zanity_findings(json.dumps([FINDING]))


if __name__ == "__main__":
    unittest.main()
