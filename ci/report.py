#!/usr/bin/env python3
"""Say whether the run passed. The run itself always concludes successfully, so this,
not the tick, is the result. usage: OUTCOMES="step=outcome ..." report.py <results> <ipa>"""
import glob
import hashlib
import json
import os
import subprocess
import sys

# Minimum number of tests each step must have executed; None for build steps.
EXPECTED = {"ipa-main": None, "ipa-spike": None, "unit": 90, "ui": 8, "card": 2}
results_dir, ipa_dir = sys.argv[1], sys.argv[2]
outcomes = dict(pair.split("=", 1) for pair in os.environ.get("OUTCOMES", "").split())
rows, problems = [], []
for step, minimum in EXPECTED.items():
    outcome = outcomes.get(step) or "did not run"
    tests = None
    path = os.path.join(results_dir, step + ".json")
    if os.path.exists(path):
        with open(path) as f:
            tests = json.load(f)
    text = " ".join(f"{k}={v}" for k, v in tests.items()) if tests else ""
    rows.append((step, outcome, text))
    if outcome != "success":
        problems.append(f"{step}: {outcome}")
    if minimum is not None and (not tests or tests["executed"] < minimum or tests["passed"] != tests["executed"]):
        problems.append(f"{step}: needs at least {minimum} tests executed and all passed, got {text or 'none'}")



def annotate(title, text):
    """Annotations can be read through the API, unlike artifacts and job summaries."""
    encoded = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(f"::notice title={title}::{encoded}", flush=True)


ipas = sorted(glob.glob(os.path.join(ipa_dir, "*.ipa")))
if len(ipas) != 2:
    problems.append(f"expected 2 IPA files, found {len(ipas)}")
verify = os.path.join(os.path.dirname(os.path.abspath(__file__)), "verify_ipa.py")
for ipa in ipas:
    with open(ipa, "rb") as f:
        data = f.read()
    check = subprocess.run([sys.executable, "-I", verify, ipa], capture_output=True, text=True)
    text = f"sha256 {hashlib.sha256(data).hexdigest()}  {len(data)} bytes\n{check.stdout}{check.stderr}"
    print(text)
    annotate(os.path.basename(ipa), text)
    if check.returncode != 0:
        problems.append(f"IPA verification failed: {os.path.basename(ipa)}")

verdict = "FAIL" if problems else "PASS"
with open(os.path.join(results_dir, "summary.json"), "w") as f:
    json.dump({"verdict": verdict, "problems": problems, "steps": rows}, f, indent=1)
table = "| step | outcome | tests |\n|---|---|---|\n" + "".join(f"| {a} | {b} | {c} |\n" for a, b, c in rows)
report = f"## VERDICT: {verdict}\n\n{table}" + "".join(f"- {p}\n" for p in problems)
print(report, flush=True)
annotate(f"VERDICT {verdict}", report)
with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a") as f:
    f.write(report)
if "GITHUB_OUTPUT" in os.environ:
    with open(os.environ["GITHUB_OUTPUT"], "a") as f:
        f.write(f"verdict={verdict}\n")
