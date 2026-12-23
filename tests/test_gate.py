import datetime
import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
import gate  # noqa: E402

HEAD = '<Benchmark xmlns="http://checklists.nist.gov/xccdf/1.2">'


def results(**rules):
    body = "".join(
        f'<rule-result idref="{gate.PREFIX}{name}" severity="{sev}"><result>{res}</result></rule-result>'
        for name, (sev, res) in rules.items())
    handle = tempfile.NamedTemporaryFile("w", suffix=".xml", delete=False)
    handle.write(f"{HEAD}<TestResult>{body}</TestResult></Benchmark>")
    handle.close()
    return gate.parse(handle.name)


def waiver(rule, expires, today=datetime.date(2026, 1, 1)):
    handle = tempfile.NamedTemporaryFile("w", suffix=".json", delete=False)
    json.dump({"waivers": [{"rule": rule, "reason": "why", "expires": expires}]}, handle)
    handle.close()
    return gate.load_waivers(handle.name, today)


class GateTest(unittest.TestCase):
    def test_high_failure_blocks(self):
        report = gate.evaluate(results(a=("high", "fail")), results(a=("high", "fail")), {})
        self.assertEqual((report["gate"], report["blocking"]), ("fail", ["a"]))

    def test_medium_failure_is_reported_but_does_not_block(self):
        report = gate.evaluate(results(a=("medium", "fail")), results(a=("medium", "fail")), {})
        self.assertEqual(report["gate"], "pass")

    def test_active_waiver_unblocks(self):
        scan = results(a=("high", "fail"))
        self.assertEqual(gate.evaluate(scan, scan, waiver("a", "2026-06-01"))["gate"], "pass")

    def test_expired_waiver_blocks_even_if_rule_passes(self):
        scan = results(a=("high", "pass"))
        report = gate.evaluate(scan, scan, waiver("a", "2025-12-31"))
        self.assertEqual((report["gate"], report["expiredWaivers"]), ("fail", ["a"]))

    def test_not_applicable_rules_are_not_counted(self):
        self.assertEqual(gate.score(results(a=("low", "pass"), b=("low", "notapplicable")))["total"], 1)

    def test_empty_file_is_an_error_not_a_pass(self):
        with self.assertRaises(SystemExit):
            results()


if __name__ == "__main__":
    unittest.main()
