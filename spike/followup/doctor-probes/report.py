#!/usr/bin/env python3
"""Spike throwaway: print markdown tables from results/<tag>.json next to this script (no analysis beyond formatting)."""
import json, os, sys
HERE = os.path.dirname(os.path.realpath(__file__))
for tag in sys.argv[1:]:
    with open(os.path.join(HERE, "results", "%s.json" % tag)) as f: d = json.load(f)
    e = d["env"]
    print("### %s: macOS %s (%s), %s %d cores, %d GiB, uptime %.0f h, %s, load avg at start %.1f / end %.1f, busy loops %d, runs per series %d\n" % (
        tag, e["macos"], e["build"], e["cpu"], e["cores"], e["mem_gib"], e["uptime_h"], e["power"], e["load_avg_1m"], d.get("env_after", {}).get("load_avg_1m", -1), d["busy_loops"], d["runs"]))
    if "timing" not in d:   # a --skip-timing run (verdicts.json): only verdict counts to show
        must = [r for r in d.get("mutants", []) if r["must_detect"]]
        print("no timing section; matrix verdicts: %d of %d PASS; must-detect cases reported FAIL: %d of %d\n" % (
            sum(r["status"] == "PASS" for r in d["matrix"]), len(d["matrix"]), sum(r["status"] == "FAIL" for r in must), len(must)))
        continue
    print("| series | median ms | min | max | p90 | run 1 |\n|---|---|---|---|---|---|")
    for k, v in d["timing"].items(): print("| %s | %s | %s | %s | %s | %s |" % (k, v["median"], v["min"], v["max"], v["p90"], v["first"]))
    print("\nthrough run-sandboxed.sh (allowed exec): median %(median)s min %(min)s max %(max)s run 1 %(first)s\n" % d["launcher_row"])
    for key in ("whole_set", "whole_set_reviewer"):
        print("| %s | median ms | min | max | p90 | run 1 |\n|---|---|---|---|---|---|" % ("builder shape set" if key == "whole_set" else "reviewer-readonly shape set"))
        for k, v in d[key].items(): print("| %s | %s | %s | %s | %s | %s |" % (k, v["median"], v["min"], v["max"], v["p90"], v["first"]))
        print()
