#!/bin/bash
# Information only (needs $UDID): is reading the icon's name while the system's alert is up
# what blocks the app? One test through the fixed picker, then two starts without XCTest:
# the change alone, and the change followed by a read. Never decides anything.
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
main_thread() {
  pid=$(pgrep -x OtfProof | head -1)
  echo "app process: ${pid:-GONE}"
  [ -n "$pid" ] || return
  sample "$pid" 1 -file "results/sample-$1.txt" >/dev/null 2>&1
  awk '/Call graph:/{on=1} on&&/Thread_/{n++} n>1{exit} on{print}' "results/sample-$1.txt" |
    grep -E "Thread_|alternateIconName|setAlternateIconName|_dispatch_sync|mach_msg2_trap|kevent_id|OtfProof.debug" | head -14 | cut -c1-200
}
fresh_simulator() {
  xcrun simctl uninstall "$UDID" app.otf.proof
  xcrun simctl shutdown "$UDID"
  xcrun simctl boot "$UDID"
  xcrun simctl bootstatus "$UDID" -b >/dev/null
}

echo "=================== the fixed picker, answering the alert"
fresh_simulator
xcodebuild test-without-building -project OtfProof.xcodeproj -scheme OtfProof -destination "id=$UDID" \
  -derivedDataPath build -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 300 \
  -only-testing:OtfProofTests/IconSwitchInfoTests > results/icon-test.log 2>&1 &
test=$!
while kill -0 $test 2>/dev/null; do
  if curl -fsS http://127.0.0.1:8787/_log 2>/dev/null | grep -q '"/icon-picker"'; then
    sleep 3
    echo "--- 3 s after the tap"
    main_thread picker
    shot picker
    break
  fi
  sleep 1
done
wait $test
grep -E "t = |Test Case .*(passed|failed)|error:|SPRINGBOARD" results/icon-test.log | grep -v "Capturing element" | tail -40 | cut -c1-300
shot after-test
echo "--- app messages"
xcrun simctl spawn "$UDID" log show --last 4m --style compact \
  --predicate 'subsystem == "app.otf.proof" AND category == "icons"' 2>/dev/null | cut -c1-250 | head -20

for case in alone read; do
  echo "=================== $case"
  fresh_simulator
  xcrun simctl install "$UDID" "$app"
  SIMCTL_CHILD_OTF_ICON_CASE=$case SIMCTL_CHILD_OTF_SKIP_HEALTH=1 \
  SIMCTL_CHILD_OTF_WEB_URL=http://127.0.0.1:8787/ SIMCTL_CHILD_OTF_SYNC_URL=http://127.0.0.1:8787 \
    xcrun simctl launch --console-pty "$UDID" app.otf.proof > "results/icon-$case.log" 2>&1 &
  console=$!
  sleep 35
  grep ICON "results/icon-$case.log" | cut -c1-250
  main_thread "$case"
  shot "$case"
  xcrun simctl terminate "$UDID" app.otf.proof >/dev/null 2>&1
  kill $console 2>/dev/null
done
