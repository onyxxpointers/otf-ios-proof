#!/usr/bin/env python3
"""A first opening on a fresh install, with the page and with none to be had. The screen is filmed
and the pictures are frames 0.5, 2, 5, 15, 30 and 60 seconds after the launch was asked for: taking
screenshots at those moments is no good, each takes many seconds here.

usage: launch.py <simulator udid> <OtfProof.app> <folder for the pictures>"""
import os
import subprocess
import sys
import signal
import tempfile
import time

udid, app, folder = sys.argv[1:4]


def simctl(*args, **kw):
    return subprocess.run(["xcrun", "simctl", *args], timeout=120, **kw)


work = tempfile.mkdtemp()
frames = os.path.join(work, "frames")
subprocess.run(["swiftc", "-O", "-o", frames, os.path.join(os.path.dirname(os.path.abspath(__file__)), "frames.swift")], check=True)


def fresh(look):
    simctl("terminate", udid, "app.otf.proof", check=False, capture_output=True)
    simctl("uninstall", udid, "app.otf.proof", check=False, capture_output=True)
    simctl("install", udid, app, check=True)
    simctl("ui", udid, "appearance", look, check=False)
    time.sleep(3)


def launch(url):
    env = dict(os.environ, SIMCTL_CHILD_OTF_WEB_URL=url, SIMCTL_CHILD_OTF_SYNC_URL="http://127.0.0.1:8787",
               SIMCTL_CHILD_OTF_SKIP_HEALTH="1")
    simctl("launch", udid, "app.otf.proof", env=env, check=True)


# Once unfilmed: the simulator's own first start of an app is many times slower than any after it.
fresh("dark")
launch("http://127.0.0.1:8787/")
time.sleep(30)

# Port 8999 has nobody on it. (A port WebKit refuses to use, such as 9, is not the same as no network.)
for name, url, look in [("first-open", "http://127.0.0.1:8787/", "dark"), ("first-open-light", "http://127.0.0.1:8787/", "light"),
                        ("no-network", "http://127.0.0.1:8999/", "dark")]:
    fresh(look)
    film = os.path.join(work, name + ".mp4")
    camera = subprocess.Popen(["xcrun", "simctl", "io", udid, "recordVideo", "--codec", "h264", film],
                              stderr=subprocess.PIPE, text=True)
    for line in camera.stderr:
        if "Recording started" in line:
            break
    start = time.monotonic()
    time.sleep(1)
    asked = time.monotonic() - start
    print("LAUNCH %s asked for at %s UTC" % (name, time.strftime("%H:%M:%S", time.gmtime())), flush=True)
    launch(url)
    print("LAUNCH %s launch returned after %.1f s" % (name, time.monotonic() - start - asked), flush=True)
    time.sleep(max(0, asked + 63 - (time.monotonic() - start)))
    camera.send_signal(signal.SIGINT)
    camera.wait(timeout=60)
    wanted = []
    for at in (0.5, 2, 5, 15, 30, 60):
        wanted += ["%.2f" % (asked + at), os.path.join(folder, "00-%s-%ss.png" % (name, str(at).replace(".", "_")))]
    subprocess.run([frames, film, *wanted], check=True, timeout=120)
    said = simctl("spawn", udid, "log", "show", "--last", "90s", "--style", "compact", "--predicate",
                  'subsystem == "app.otf.proof" AND category == "page"', check=False, capture_output=True, text=True).stdout
    for line in said.splitlines()[-12:]:
        print("LAUNCHLOG %s %s" % (name, line[:220]), flush=True)
simctl("terminate", udid, "app.otf.proof", check=False, capture_output=True)
simctl("uninstall", udid, "app.otf.proof", check=False)
simctl("ui", udid, "appearance", "light", check=False)
