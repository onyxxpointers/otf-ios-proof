#!/usr/bin/env python3
"""Inspect an IPA without Apple tools: entitlements from the Mach-O code signatures,
Info.plist keys, extensions, provisioning files and leftover test code.
Exits non-zero if anything required is missing."""
import plistlib
import struct
import sys
import zipfile

HEALTH = "com.apple.developer.healthkit"
GROUPS = "com.apple.security.application-groups"
TEST_MARKERS = [b"prooflog", b"OTF_RING_TEST", b"ringchain", b"OTF_TEST_", b"OTF_RUN_INTENTS", b"OTF_RUN_PAY_INTENT",
                b"OTF_SKIP_HEALTH", b"OTF_SYNC_URL", b"OTF_WEB_URL", b"OTF_WITH_ISLAND", b"127.0.0.1", b"Stub session"]

EXPECTED = {
    "app.otf.proof": {HEALTH: True, GROUPS: ["group.otf.proof"]},
    "app.otf.proof.widget": {GROUPS: ["group.otf.proof"]},
    "app.otf.spike": {HEALTH: True, GROUPS: ["group.otf.spike"]},
    "app.otf.spike.widget": {GROUPS: ["group.otf.spike"]},
}


def entitlements(data):
    base = 0
    if data[:4] == b"\xca\xfe\xba\xbe":
        base = struct.unpack(">I", data[16:20])[0]
    if struct.unpack("<I", data[base:base + 4])[0] != 0xFEEDFACF:
        return None
    ncmds = struct.unpack("<I", data[base + 16:base + 20])[0]
    cmd = base + 32
    for _ in range(ncmds):
        kind, size = struct.unpack("<II", data[cmd:cmd + 8])
        if kind == 0x1D:
            sig = base + struct.unpack("<I", data[cmd + 8:cmd + 12])[0]
            magic, _, count = struct.unpack(">III", data[sig:sig + 12])
            if magic != 0xFADE0CC0:
                return None
            for i in range(count):
                rel = struct.unpack(">I", data[sig + 16 + i * 8:sig + 20 + i * 8])[0]
                blob, length = struct.unpack(">II", data[sig + rel:sig + rel + 8])
                if blob == 0xFADE7171:
                    return plistlib.loads(data[sig + rel + 8:sig + rel + length])
        cmd += size
    return None


def main(path):
    failures = []
    z = zipfile.ZipFile(path)
    names = z.namelist()
    bundles = sorted(n[:-len("Info.plist")] for n in names
                     if n.endswith("Info.plist") and (n[:-len("Info.plist")].endswith((".app/", ".appex/"))))
    if not bundles:
        sys.exit("FAIL: no app bundle in " + path)
    print(path)
    seen = []
    for b in bundles:
        info = plistlib.loads(z.read(b + "Info.plist"))
        bid = info.get("CFBundleIdentifier")
        exe = z.read(b + info["CFBundleExecutable"])
        ents = entitlements(exe)
        seen.append(bid)
        print(f"  {b}\n    bundle id: {bid}\n    entitlements: {ents}")
        for key in ["MinimumOSVersion", "NSExtension", "NSSupportsLiveActivities", "UIBackgroundModes",
                    "BGTaskSchedulerPermittedIdentifiers", "NSHealthShareUsageDescription",
                    "NSHealthUpdateUsageDescription", "NSFaceIDUsageDescription", "NSAppTransportSecurity"]:
            if key in info:
                print(f"    {key}: {info[key]}")
        if "NSAlarmKitUsageDescription" in info:
            failures.append(f"{bid}: AlarmKit usage description present")
        print(f"    embedded.mobileprovision: {b + 'embedded.mobileprovision' in names}")
        for key, value in EXPECTED.get(bid, {}).items():
            if not ents or ents.get(key) != value:
                failures.append(f"{bid}: entitlement {key} is {ents.get(key) if ents else None}, expected {value}")
        if bid not in EXPECTED:
            failures.append(f"unexpected bundle {bid}")
        if bid == "app.otf.proof":
            schemes = [s for t in info.get("CFBundleURLTypes", []) for s in t.get("CFBundleURLSchemes", [])]
            if "otfrenew" not in schemes or "otfproof" not in schemes or "sidestore" not in info.get("LSApplicationQueriesSchemes", []):
                failures.append(f"{bid}: renewal URL schemes missing from Info.plist")
            icons = info.get("CFBundleIcons", {})
            primary = icons.get("CFBundlePrimaryIcon", {}).get("CFBundleIconName")
            alternates = set(icons.get("CFBundleAlternateIcons", {}))
            designs = {f"Icon{n:02d}" for n in range(1, 13)}
            print(f"    main icon: {primary}, alternates: {len(alternates)}")
            if primary not in designs or alternates - {primary} != designs - {primary}:
                failures.append(f"{bid}: main icon {primary}, alternates {sorted(alternates)}")
            if b"RenewalDoneIntent" not in z.read(b + "Metadata.appintents/extract.actionsdata"):
                failures.append(f"{bid}: the Renewal done action is missing from the App Intents metadata")
            if b"LogCardPaymentIntent" not in z.read(b + "Metadata.appintents/extract.actionsdata"):
                failures.append(f"{bid}: the card payment action is missing from the App Intents metadata")
        if "NSAppTransportSecurity" in info or "NSHealthUpdateUsageDescription" in info:
            failures.append(f"{bid}: test-only Info.plist key in a device build")
    main_id = seen[0] if seen else ""
    if not any(s.startswith(main_id + ".") for s in seen[1:]):
        failures.append("no embedded widget extension")
    for n in names:
        if n.endswith("/"):
            continue
        data = z.read(n)
        if b"AlarmKit" in data:
            failures.append(f"AlarmKit referenced by {n}")
        for marker in TEST_MARKERS:
            if marker in data:
                failures.append(f"test string {marker.decode()} found in {n}")
    for f in failures:
        print("  FAIL:", f)
    if not failures:
        print("  OK: entitlements present, extension embedded, no test code")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(max(main(p) for p in sys.argv[1:]))
