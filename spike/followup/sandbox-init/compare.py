#!/usr/bin/env python3
"""Spike throwaway (follow-up task 1.2): compare the verdicts of two result trees (sandbox-exec vs sbinit) of the same probe set.
Usage: compare.py <results-exec> <results-init>
Verdict = the `outcome` (and, for the S2 attacks, the `canary FOUND|not found` and `pid visible|not visible` parts of `detail`) of each named probe/attack in the JSON lists, every *.exit file, and the text files (compared line by line).
Digit runs of 4+ not preceded by a letter, digit, colon or `svc-` (so: pids and byte counts, not ports written as `host:PORT` or the listeners' `svc-PORT` banner) are normalised before comparing text and `detail`.
Prints a count of identical verdicts and lists every difference; `detail` strings are compared separately (informational: pids, timings, messages).
Exit status: 0 = no difference; 1 = at least one verdict differs or a file exists in only one tree; 2 = usage, or a tree is missing or empty.
Python 3 stdlib only."""
import json, os, re, sys

def norm(t): return re.sub(r"(?<![:\w])(?<!svc-)\d{4,}", "N", t)   # pids, pid-derived marker names and byte counts differ between any two runs; ports (host:PORT, banner svc-PORT) are kept

def tree(root):
    out = {}
    for d, _, fs in os.walk(root):
        for f in fs:
            out[os.path.relpath(os.path.join(d, f), root)] = os.path.join(d, f)
    return out

if len(sys.argv) != 3: print("usage: compare.py <results-exec> <results-init>", file=sys.stderr); sys.exit(2)
a, b = tree(sys.argv[1]), tree(sys.argv[2])
if not a or not b: print("compare.py: a result tree is missing or empty: nothing was compared", file=sys.stderr); sys.exit(2)
verdicts = same = 0
diffs, detail_diffs, only = [], [], sorted(set(a) ^ set(b))
for rel in sorted(set(a) & set(b)):
    pa, pb = a[rel], b[rel]
    if rel.endswith(".json"):
        ja, jb = json.load(open(pa)), json.load(open(pb))
        if isinstance(ja, list) and all(isinstance(x, dict) and "outcome" in x for x in ja):
            def index(lst):   # names repeat (e.g. several `read-path` attacks): pair by (name, occurrence number), never collapse
                seen, d = {}, {}
                for x in lst:
                    n = x.get("attack") or x.get("probe") or x.get("name"); seen[n] = seen.get(n, 0) + 1; d[f"{n}#{seen[n]}"] = x
                return d
            da, db = index(ja), index(jb)
            for k in sorted(set(da) | set(db)):
                verdicts += 1
                sig = lambda x: (x["outcome"], re.findall(r"canary (?:FOUND|not found)|pid (?:not )?visible", str(x.get("detail"))))   # the S2 canary result lives in `detail`: part of the verdict
                if k not in da or k not in db or sig(da[k]) != sig(db[k]):
                    diffs.append(f"{rel} :: {k}: {sig(da[k]) if k in da else None} vs {sig(db[k]) if k in db else None}")
                else:
                    same += 1
                    if norm(str(da[k].get("detail"))) != norm(str(db[k].get("detail"))): detail_diffs.append(f"{rel} :: {k}: {da[k].get('detail')!r} vs {db[k].get('detail')!r}")
            continue
        if rel.endswith("result.json"):   # the fake CLI's envelope: compare the status field only (the rest holds run-specific text)
            verdicts += 1
            if ja.get("status") == jb.get("status"): same += 1
            else: diffs.append(f"{rel}: status {ja.get('status')} vs {jb.get('status')}")
            continue
    ta, tb = open(pa, errors="replace").read(), open(pb, errors="replace").read()
    verdicts += 1
    if norm(ta) == norm(tb): same += 1
    else:
        la, lb = ta.splitlines(), tb.splitlines()
        diffs.append(f"{rel}: text differs ({len(la)} vs {len(lb)} lines); first differing line: " +
                     next((f"{x!r} vs {y!r}" for x, y in zip(la, lb) if x != y), "length only"))
print(f"verdicts compared: {verdicts}; identical: {same}; different: {len(diffs)}; files only in one tree (not in the verdict count, each a difference): {len(only)} ")
for d in diffs: print("DIFF  ", d[:400])
for o in only: print("ONLY  ", o, "(in first tree)" if o in a else "(in second tree)", "(counted as different)")
print(f"detail-only differences (same verdict): {len(detail_diffs)}")
for d in detail_diffs: print("detail", d[:300])
sys.exit(1 if diffs or only else 0)
