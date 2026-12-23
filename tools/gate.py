#!/usr/bin/env python3
"""Turn two OpenSCAP results files and a waiver list into a pass/fail gate and a summary."""
import argparse
import datetime
import json
import sys
import xml.etree.ElementTree as ET

PREFIX = "xccdf_org.ssgproject.content_rule_"
COUNTED = ("pass", "fail", "error", "unknown", "fixed")


def local(tag):
    return tag.rsplit("}", 1)[-1]


def parse(path):
    """Return {rule: {result, severity, title, refs}} for every rule that was evaluated."""
    titles, refs, results = {}, {}, {}
    for el in ET.parse(path).getroot().iter():
        name = local(el.tag)
        if name == "Rule":
            rule = el.get("id", "").replace(PREFIX, "")
            for child in el:
                if local(child.tag) == "title":
                    titles[rule] = "".join(child.itertext()).strip()
                elif local(child.tag) == "reference" and "800-53" in child.get("href", ""):
                    refs.setdefault(rule, []).append((child.text or "").strip())
        elif name == "rule-result":
            rule = el.get("idref", "").replace(PREFIX, "")
            value = next((c.text for c in el if local(c.tag) == "result"), "unknown")
            if value in COUNTED:
                results[rule] = {"result": value, "severity": el.get("severity", "unknown")}
    if not results:
        raise SystemExit(f"{path}: no rule results found. Is this an oscap --results file?")
    for rule, row in results.items():
        row["title"] = titles.get(rule, rule)
        row["refs"] = refs.get(rule, [])
    return results


def load_waivers(path, today):
    with open(path) as handle:
        waivers = json.load(handle)["waivers"]
    for w in waivers:
        missing = {"rule", "reason", "expires"} - set(w)
        if missing:
            raise SystemExit(f"{path}: waiver {w.get('rule', '?')} is missing {', '.join(sorted(missing))}")
        w["expired"] = datetime.date.fromisoformat(w["expires"]) < today
    return {w["rule"]: w for w in waivers}


def score(results):
    passed = sum(r["result"] in ("pass", "fixed") for r in results.values())
    return {"passed": passed, "total": len(results), "percent": round(100 * passed / len(results), 1)}


def evaluate(baseline, hardened, waivers):
    rows, blocking = [], []
    for rule, row in sorted(hardened.items()):
        failed = row["result"] not in ("pass", "fixed")
        waiver = waivers.get(rule)
        waived = bool(waiver) and not waiver["expired"]
        if failed and row["severity"] == "high" and not waived:
            blocking.append(rule)
        rows.append({
            "rule": rule, "title": row["title"], "severity": row["severity"], "refs": row["refs"],
            "before": baseline.get(rule, {}).get("result", "not-run"), "after": row["result"],
            "waiver": waiver["reason"] if waived else None,
        })
    expired = sorted(r for r, w in waivers.items() if w["expired"])
    return {
        "profile": "DISA STIG (scap-security-guide)", "baseline": score(baseline), "hardened": score(hardened),
        "blocking": blocking, "expiredWaivers": expired, "gate": "fail" if blocking or expired else "pass",
        "rules": rows,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    check = sub.add_parser("check", help="gate a hardened scan")
    check.add_argument("--baseline", required=True)
    check.add_argument("--hardened", required=True)
    check.add_argument("--waivers", required=True)
    check.add_argument("--summary", help="write summary JSON here")
    check.add_argument("--as-of", type=datetime.date.fromisoformat, help="judge waiver expiry on this date instead of today")
    skip = sub.add_parser("skip-tags", help="print waived rules as ansible --skip-tags")
    skip.add_argument("--waivers", required=True)
    args = parser.parse_args(argv)

    waivers = load_waivers(args.waivers, getattr(args, "as_of", None) or datetime.date.today())
    if args.command == "skip-tags":
        print(",".join(sorted(r for r, w in waivers.items() if not w["expired"])) or "never")
        return 0

    report = evaluate(parse(args.baseline), parse(args.hardened), waivers)
    report["generated"] = datetime.date.today().isoformat()
    if args.summary:
        with open(args.summary, "w") as handle:
            json.dump(report, handle, indent=1)
    for name in ("baseline", "hardened"):
        s = report[name]
        print(f"{name:9} {s['passed']}/{s['total']} rules pass ({s['percent']}%)")
    for rule in report["blocking"]:
        print(f"BLOCK high severity, no waiver: {rule}")
    for rule in report["expiredWaivers"]:
        print(f"BLOCK expired waiver: {rule}")
    print(f"gate: {report['gate']}")
    return 0 if report["gate"] == "pass" else 1


if __name__ == "__main__":
    sys.exit(main())
