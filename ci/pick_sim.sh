#!/bin/bash
# Prints the udid of an iPhone simulator on the newest installed iOS runtime that the
# selected Xcode's SDK covers.
sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
xcrun simctl list devices available -j | python3 -I -c '
import json, re, sys
sdk = tuple(int(x) for x in sys.argv[1].split(".")[:2])
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    m = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", runtime)
    version = (int(m[1]), int(m[2])) if m else None
    phones = [d for d in devices if re.match(r"iPhone 1[67]\b", d["name"])]
    if version and version <= sdk and phones:
        phones.sort(key=lambda d: d["name"] != "iPhone 17 Pro")
        found.append((version, phones[0]["name"], phones[0]["udid"]))
if not found:
    sys.exit("no iPhone simulator for iOS up to " + sys.argv[1])
version, name, udid = max(found)
print(f"simulator: {name}, iOS {version[0]}.{version[1]}", file=sys.stderr)
print(udid)
' "$sdk"
