#!/bin/bash
# Prints the udid of an available iPhone simulator on the newest installed iOS 18 runtime.
xcrun simctl list devices available -j | python3 -I -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted((r for r in devices if "iOS-18" in r), reverse=True):
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone 16")]
    if phones:
        print(phones[0]["udid"]); break
else:
    sys.exit("no iOS 18 iPhone simulator")
'
