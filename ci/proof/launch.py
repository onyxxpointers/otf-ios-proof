#!/usr/bin/env python3
"""A first opening, pictured 0.5, 2 and 5 seconds after the app is started, on a fresh install:
with the page, and with none to be had.

usage: launch.py <simulator udid> <OtfProof.app> <folder for the pictures>"""
import os
import subprocess
import sys
import threading
import time

udid, app, folder = sys.argv[1:4]


def simctl(*args, **kw):
    return subprocess.run(["xcrun", "simctl", *args], timeout=120, **kw)


for name, url, look in [("first-open", "http://127.0.0.1:8787/", "dark"), ("first-open-light", "http://127.0.0.1:8787/", "light"),
                        ("no-network", "http://127.0.0.1:9/", "dark")]:
    simctl("terminate", udid, "app.otf.proof", check=False, capture_output=True)
    simctl("uninstall", udid, "app.otf.proof", check=False)
    simctl("install", udid, app, check=True)
    simctl("ui", udid, "appearance", look, check=False)
    time.sleep(3)
    env = dict(os.environ, SIMCTL_CHILD_OTF_WEB_URL=url, SIMCTL_CHILD_OTF_SYNC_URL="http://127.0.0.1:8787",
               SIMCTL_CHILD_OTF_SKIP_HEALTH="1")
    simctl("launch", udid, "app.otf.proof", env=env, check=True)
    start = time.monotonic()

    def picture(at):
        time.sleep(max(0, at - (time.monotonic() - start)))
        began = time.monotonic() - start
        simctl("io", udid, "screenshot", os.path.join(folder, "00-%s-%ss.png" % (name, str(at).replace(".", "_"))),
               check=False, capture_output=True)
        print("LAUNCH %s wanted %.1f s, taken %.2f to %.2f s" % (name, at, began, time.monotonic() - start), flush=True)

    threads = [threading.Thread(target=picture, args=(at,)) for at in (0.5, 2, 5, 15)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
simctl("terminate", udid, "app.otf.proof", check=False, capture_output=True)
simctl("uninstall", udid, "app.otf.proof", check=False)
simctl("ui", udid, "appearance", "light", check=False)
