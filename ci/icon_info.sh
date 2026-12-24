#!/bin/bash
# Information only (needs $UDID and the running stub): what happens when the app changes its
# icon. Prints main thread samples, a small screenshot and the logs. Never decides anything.
xcodebuild test -project OtfProof.xcodeproj -scheme OtfProof -destination "id=$UDID" \
  -derivedDataPath build -resultBundlePath icon.xcresult -parallel-testing-enabled NO \
  -only-testing:OtfProofTests/IconSwitchInfoTests CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
  > results/icon-build.log 2>&1 &
build=$!

seen=" "
for _ in $(seq 1 1200); do
  kill -0 $build 2>/dev/null || break
  log=$(curl -fsS http://127.0.0.1:8787/_log 2>/dev/null)
  for marker in icon-direct icon-picker; do
    case "$seen" in *" $marker "*) continue ;; esac
    case "$log" in *"\"/$marker\""*) ;; *) continue ;; esac
    seen="$seen$marker "
    sleep 8
    echo "=================== $marker: 8 s after the call ==================="
    for process in OtfProof SpringBoard; do
      for pid in $(pgrep -x "$process"); do
        echo "--- main thread of $process ($pid)"
        sample "$pid" 2 -mayDie 2>/dev/null | awk '/Thread_[0-9]+.*main-thread|Thread_[0-9]+ +DispatchQueue_1:/{on=1;n=0} on{print; n++} n>60{on=0}' | cut -c1-220
      done
    done
    xcrun simctl io "$UDID" screenshot "results/$marker.png" >/dev/null 2>&1 &&
      sips -Z 420 -s format jpeg -s formatOptions 45 "results/$marker.png" --out "results/$marker.jpg" >/dev/null 2>&1 &&
      { echo "--- screenshot $marker (base64 jpeg)"; base64 -i "results/$marker.jpg" | tr -d '\n'; echo; }
  done
  sleep 1
done
wait $build
echo "=================== tests"
grep -E "Test Case .*(passed|failed)|error:" results/icon-build.log | cut -c1-300
echo "=================== app, icon messages"
xcrun simctl spawn "$UDID" log show --last 8m --info --debug --style compact \
  --predicate 'subsystem == "app.otf.proof" AND category == "icons"' 2>/dev/null | cut -c1-300
echo "=================== system, around the icon"
xcrun simctl spawn "$UDID" log show --last 8m --info --style compact \
  --predicate '(process == "SpringBoard" OR process == "lsd" OR process == "iconservicesagent" OR process == "OtfProof") AND (eventMessage CONTAINS[c] "alternate" OR eventMessage CONTAINS[c] "icon name" OR eventMessage CONTAINS[c] "IconName" OR eventMessage CONTAINS[c] "iconservices" OR eventMessage CONTAINS[c] "changed the icon" OR (eventMessage CONTAINS[c] "icon" AND eventMessage CONTAINS "app.otf.proof"))' 2>/dev/null |
  grep -v XCTAutomationSupport | cut -c1-400 | head -150
