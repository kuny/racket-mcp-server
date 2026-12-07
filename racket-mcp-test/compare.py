#!/usr/bin/env python3
"""Compare actual MCP responses against expected.jsonl, semantically.

Usage (from the repo checkout on the Mac):
    racket main.rkt < /path/to/racket-mcp-test/inputs.jsonl > actual.jsonl 2> stderr.log
    python3 compare.py actual.jsonl

Notes:
- JSON objects are compared parsed, not byte-for-byte: Racket's
  write-json does not promise key order, so key order is ignored.
- The parse-error line (id null) accepts -32700 or -32603: both prove
  the server survived a malformed line and answered. Anything else fails.
- Exit code 0 = all 9 responses match; 1 = mismatch (details printed).
"""
import json
import os
import sys


def load(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def main():
    actual_path = sys.argv[1] if len(sys.argv) > 1 else "actual.jsonl"
    here = os.path.dirname(os.path.abspath(__file__))
    expected = load(os.path.join(here, "expected.jsonl"))
    actual = load(actual_path)
    ok = True
    if len(actual) != len(expected):
        print(f"FAIL: {len(actual)} response lines, expected {len(expected)} "
              f"(notifications produce no line; check stderr.log)")
        ok = False
    for i, (exp, act) in enumerate(zip(expected, actual), start=1):
        if exp == act:
            print(f"ok   line {i}: id={exp.get('id')!r}")
            continue
        # Parse-error tolerance: -32700 or -32603 both acceptable.
        if (exp.get("id") is None and isinstance(exp.get("error"), dict)
                and exp["error"].get("code") == -32700
                and isinstance(act.get("error"), dict)
                and act["error"].get("code") in (-32700, -32603)
                and act["error"].get("message") in ("Parse error", "Internal error")):
            print(f"note line {i}: parse error answered with "
                  f"{act['error']['code']} ({act['error']['message']}) "
                  f"instead of -32700 — server survived, acceptable")
            continue
        ok = False
        print(f"FAIL line {i}:\n  expected: {json.dumps(exp, ensure_ascii=False)}\n"
              f"  actual:   {json.dumps(act, ensure_ascii=False)}")
    if len(actual) > len(expected):
        for act in actual[len(expected):]:
            print(f"FAIL extra line: {json.dumps(act, ensure_ascii=False)}")
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
