#!/usr/bin/env python3
"""Print how many tests actually ran, and fail if that is zero or any did not pass."""
import json
import subprocess
import sys

summary = json.loads(subprocess.check_output(
    ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", sys.argv[1]]))
total, passed, failed, skipped = (summary.get(k, 0) for k in ("totalTestCount", "passedTests", "failedTests", "skippedTests"))
line = f"executed={total} passed={passed} failed={failed} skipped={skipped}"
print(line)
with open(sys.argv[2], "a") as f:
    f.write(f"### Tests: {line}\n")
with open("counts.json", "w") as f:
    json.dump({"executed": total, "passed": passed, "failed": failed, "skipped": skipped}, f)
for failure in summary.get("testFailures", []):
    print(failure.get("testName"), "-", failure.get("failureText"))
sys.exit(0 if total >= int(sys.argv[3]) and passed == total else 1)
