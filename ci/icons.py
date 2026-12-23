#!/usr/bin/env python3
"""Put 1024x1024 PNGs (no transparency) into the icon slots, with their in-app previews.
usage: ci/icons.py main=file.png 1=file.png ... 6=file.png   (only the slots given change)"""
import json
import os
import shutil
import struct
import sys

CATALOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "OtfProof", "Assets.xcassets")
INFO = {"author": "xcode", "version": 1}


def check(path):
    with open(path, "rb") as f:
        head = f.read(26)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit(path + " is not a PNG")
    width, height, _, colour = struct.unpack(">IIBB", head[16:26])
    if (width, height) != (1024, 1024) or colour in (4, 6):
        sys.exit(path + " must be 1024x1024 without transparency")


def put(folder, source, image):
    os.makedirs(folder, exist_ok=True)
    for old in os.listdir(folder):
        os.remove(os.path.join(folder, old))
    shutil.copyfile(source, os.path.join(folder, "icon1024.png"))
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [dict(image, filename="icon1024.png")], "info": INFO}, f, indent=2)


def main(args):
    slots = {"main": "AppIcon", **{str(n): f"AppIconAlt{n}" for n in range(1, 7)}}
    pairs = [a.partition("=") for a in args]
    for slot, _, path in pairs:
        if slot not in slots:
            sys.exit("unknown slot " + slot)
        check(path)
    for slot, _, path in pairs:
        put(os.path.join(CATALOG, slots[slot] + ".appiconset"), path,
            {"idiom": "universal", "platform": "ios", "size": "1024x1024"})
        put(os.path.join(CATALOG, "Preview" + slots[slot] + ".imageset"), path, {"idiom": "universal"})


if __name__ == "__main__":
    main(sys.argv[1:])
