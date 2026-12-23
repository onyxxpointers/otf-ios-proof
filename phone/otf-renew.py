#!/usr/bin/env python3
"""`otf-renew`: `siboot refresh`, then tell OTF the new end date if OTF really got one.

A Shortcut cannot know whether a refresh worked: a-Shell's "Execute Command" hands the
command to the app and the Shortcut moves on. So the report comes from here, after the
refresh, and only when siboot's own record of OTF's end date moved forward.
"""

import json
import os
import runpy
import subprocess
import sys

APP = "app.otf.proof"
DOCS = os.path.join(os.path.expanduser("~"), "Documents")


def state_dir():
    return os.environ.get("SIBOOT_HOME") or os.path.join(DOCS, ".siboot")


def expiry(directory):
    """OTF's profile end (unix seconds) in siboot's installed.json; 0 when unknown."""
    try:
        with open(os.path.join(directory, "installed.json"), "rb") as f:
            entries = json.load(f)
        return max((int(e.get("expires") or 0) for e in entries
                    if isinstance(e, dict) and e.get("original_id") == APP), default=0)
    except (OSError, ValueError, TypeError):
        return 0


def refresh(command):
    argv = sys.argv
    sys.argv = [command, "refresh"]
    try:
        runpy.run_path(command, run_name="__main__")
    except SystemExit:
        pass
    finally:
        sys.argv = argv


def run(directory, do_refresh, open_url):
    before = expiry(directory)
    do_refresh()
    after = expiry(directory)
    if after <= before:
        print("OTF's end date did not change. OTF was not told it is renewed.")
        return 1
    open_url("otfrenew://renewed?until=%d" % after)
    return 0


def main():
    command = os.path.join(DOCS, "bin", "siboot")
    if not os.path.isfile(command):
        print("siboot is not installed. Install it first.")
        return 1
    return run(state_dir(), lambda: refresh(command), lambda url: subprocess.run(["openurl", url]))


if __name__ == "__main__":
    sys.exit(main())
