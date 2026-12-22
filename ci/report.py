#!/usr/bin/env python3
"""Combine the job results into the run's verdict. The run itself always concludes
successfully, so this, not the tick, says whether it passed.
usage: report.py <results dir> <ipa dir>"""
import glob
import json
import os
import subprocess
import sys

# Minimum number of tests each job must have executed; None for build jobs.
EXPECTED = {"unit": 52, "ui": 3, "ui-renewal-card": 2, "ipa-main": None, "ipa-spike": None}
results_dir, ipa_dir = sys.argv[1], sys.argv[2]
rows, problems = [], []
for job, minimum in EXPECTED.items():
    path = os.path.join(results_dir, job + ".json")
    if not os.path.exists(path):
        rows.append((job, "did not report", ""))
        problems.append(f"{job}: did not report")
        continue
    with open(path) as f:
        result = json.load(f)
    tests = result.get("tests")
    text = " ".join(f"{k}={v}" for k, v in tests.items()) if tests else ""
    rows.append((job, result["status"], text))
    if result["status"] != "success":
        problems.append(f"{job}: {result['status']}")
    if minimum is not None and (not tests or tests["executed"] < minimum or tests["passed"] != tests["executed"]):
        problems.append(f"{job}: needs at least {minimum} tests executed and all passed, got {text or 'none'}")

# Check the packaged files again, on a different machine from the one that built them.
ipas = sorted(glob.glob(os.path.join(ipa_dir, "*.ipa")))
if len(ipas) != 2:
    problems.append(f"expected 2 IPA files, found {len(ipas)}")
if ipas:
    verify = os.path.join(os.path.dirname(os.path.abspath(__file__)), "verify_ipa.py")
    if subprocess.call([sys.executable, "-I", verify, *ipas]) != 0:
        problems.append("IPA verification failed")

verdict = "FAIL" if problems else "PASS"
with open(os.path.join(results_dir, "summary.json"), "w") as f:
    json.dump({"verdict": verdict, "problems": problems, "jobs": rows}, f, indent=1)
table = "| job | status | tests |\n|---|---|---|\n" + "".join(f"| {a} | {b} | {c} |\n" for a, b, c in rows)
report = f"## VERDICT: {verdict}\n\n{table}" + "".join(f"- {p}\n" for p in problems)
print(report, flush=True)
with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a") as f:
    f.write(report)
if "GITHUB_OUTPUT" in os.environ:
    with open(os.environ["GITHUB_OUTPUT"], "a") as f:
        f.write(f"verdict={verdict}\n")
