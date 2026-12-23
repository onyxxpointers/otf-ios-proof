#!/usr/bin/env python3
"""Fill the asset catalog from a folder of icon-NN.png files (1024x1024, no transparency):
one icon set and one small in-app preview per design. Needs Pillow; run locally, not in CI.
usage: ci/icons.py <folder>
Which design is the main icon is ASSETCATALOG_COMPILER_APPICON_NAME in project.yml."""
import json
import os
import re
import shutil
import sys

from PIL import Image

CATALOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "OtfProof", "Assets.xcassets")
INFO = {"author": "xcode", "version": 1}


def write(folder, image):
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [image], "info": INFO}, f, indent=2)


def main(source):
    files = sorted(f for f in os.listdir(source) if re.fullmatch(r"icon-\d\d\.png", f))
    for name in files:
        path = os.path.join(source, name)
        with Image.open(path) as picture:
            if picture.size != (1024, 1024) or picture.mode != "RGB":
                sys.exit(name + " must be a 1024x1024 PNG without transparency")
            icon = "Icon" + name[5:7]
            full = os.path.join(CATALOG, icon + ".appiconset")
            small = os.path.join(CATALOG, "Preview" + icon + ".imageset")
            os.makedirs(full, exist_ok=True)
            os.makedirs(small, exist_ok=True)
            shutil.copyfile(path, os.path.join(full, "icon1024.png"))
            write(full, {"filename": "icon1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"})
            picture.resize((256, 256), Image.LANCZOS).save(os.path.join(small, "preview.png"), optimize=True)
            write(small, {"filename": "preview.png", "idiom": "universal"})
    print(len(files), "icons")


if __name__ == "__main__":
    main(sys.argv[1])
