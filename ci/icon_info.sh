#!/bin/bash
# Information only (needs $UDID): does changing the app icon really stop the app, or only the
# tests? Three starts without XCTest (nothing presented, over the picker, after closing it),
# then one test that answers the system's alert by position. Never decides anything.
plist=OtfProof/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" "$plist" 2>/dev/null
/usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$plist" 2>/dev/null
nohup python3 -I ci/stub.py > results/stub.log 2>&1 &
curl -fsS --retry 60 --retry-delay 1 --retry-connrefused http://127.0.0.1:8787/_log >/dev/null

xcodebuild build-for-testing -project OtfProof.xcodeproj -scheme OtfProof -destination "id=$UDID" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > results/icon-build.log 2>&1 ||
  { grep -E "error:" results/icon-build.log | head -20; exit 1; }
app=$(ls -d build/Build/Products/*-iphonesimulator/OtfProof.app | head -1)

shot() {
  xcrun simctl io "$UDID" screenshot "results/$1.png" >/dev/null 2>&1 &&
    sips -Z 420 -s format jpeg -s formatOptions 45 "results/$1.png" --out "results/$1.jpg" >/dev/null 2>&1 &&
    { echo "--- screenshot $1 (base64 jpeg)"; base64 -i "results/$1.jpg" | tr -d '\n'; echo; }
}

for case in plain sheet closed; do
  xcrun simctl uninstall "$UDID" app.otf.proof
  xcrun simctl install "$UDID" "$app"
  SIMCTL_CHILD_OTF_ICON_CASE=$case SIMCTL_CHILD_OTF_ICON_PICKER=1 SIMCTL_CHILD_OTF_SKIP_HEALTH=1 \
  SIMCTL_CHILD_OTF_WEB_URL=http://127.0.0.1:8787/ SIMCTL_CHILD_OTF_SYNC_URL=http://127.0.0.1:8787 \
    xcrun simctl launch --console-pty "$UDID" app.otf.proof > "results/icon-$case.log" 2>&1 &
  console=$!
  sleep 35
  echo "=================== $case"
  grep ICON "results/icon-$case.log" | cut -c1-300
  pid=$(pgrep -x OtfProof | head -1)
  echo "app process: ${pid:-GONE}"
  if [ -n "$pid" ]; then
    sample "$pid" 1 -file "results/sample-$case.txt" >/dev/null 2>&1
    awk '/Call graph:/{on=1} on&&/Thread_/{n++} n>1{exit} on{print}' "results/sample-$case.txt" | head -45 | cut -c1-200
  fi
  shot "$case"
  xcrun simctl terminate "$UDID" app.otf.proof >/dev/null 2>&1
  kill $console 2>/dev/null
done

xcrun simctl uninstall "$UDID" app.otf.proof
echo "=================== test that answers the alert by position"
xcodebuild test-without-building -project OtfProof.xcodeproj -scheme OtfProof -destination "id=$UDID" \
  -derivedDataPath build -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 300 \
  -only-testing:OtfProofTests/IconSwitchInfoTests > results/icon-test.log 2>&1
grep -E "t = |Test Case .*(passed|failed)|error:" results/icon-test.log | grep -v "Capturing element" | tail -45 | cut -c1-300
shot after-test
echo "=================== system, last three minutes"
xcrun simctl spawn "$UDID" log show --last 3m --style compact \
  --predicate '(process == "SpringBoard" OR process == "lsd") AND (eventMessage CONTAINS[c] "alternate icon" OR eventMessage CONTAINS[c] "alternateIcon" OR eventMessage CONTAINS[c] "changed the icon" OR (eventMessage CONTAINS[c] "alert" AND eventMessage CONTAINS "app.otf.proof"))' 2>/dev/null |
  cut -c1-300 | tail -30
