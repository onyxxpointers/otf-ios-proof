#!/usr/bin/env python3
"""Write one job's real outcome, for the report job. usage: record.py <job> <job status>"""
import json
import os
import sys

job, status = sys.argv[1], sys.argv[2]
result = {"job": job, "status": status}
if os.path.exists("counts.json"):
    with open("counts.json") as f:
        result["tests"] = json.load(f)
os.makedirs("results", exist_ok=True)
with open(f"results/{job}.json", "w") as f:
    json.dump(result, f)
line = f"RESULT job={job} status={status} tests={result.get('tests', 'none recorded')}"
print(line)
with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a") as f:
    f.write(line + "\n")
