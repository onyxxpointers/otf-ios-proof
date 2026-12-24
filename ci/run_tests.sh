#!/bin/bash
# usage: run_tests.sh <name> <scheme> <minimum executed> [xcodebuild options]   (simulator id in $UDID)
# Fails if xcodebuild fails, or fewer tests than the minimum ran, or any did not pass.
set -uo pipefail
name=$1
xcodebuild test -project OtfProof.xcodeproj -scheme "$2" -destination "id=$UDID" \
  -derivedDataPath build -resultBundlePath "$name.xcresult" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- "${@:4}"
build=$?
ci/test_count.py "$name.xcresult" "${GITHUB_STEP_SUMMARY:-/dev/null}" "$3"
count=$?
if [ -f counts.json ]; then mv counts.json "results/$name.json"; fi
if [ "$name" = ui ]; then
  xcrun simctl spawn "$UDID" log show --last 15m --info --predicate 'subsystem == "app.otf.proof" OR (process == "OtfProof" AND eventMessage CONTAINS[c] "health")' > results/app.log 2>/dev/null
  tail -n 40 results/app.log | cut -c1-300
fi
[ $build -eq 0 ] && [ $count -eq 0 ]
