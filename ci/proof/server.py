#!/usr/bin/env python3
"""For the proof screenshots only: serves a copy of the published dashboard from this machine,
with a stand-in for the sync worker holding invented data. Nothing reaches the live account.

usage: server.py <folder for the copy>"""
import base64
import json
import os
import re
import socketserver
import subprocess
import sys
import urllib.request
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SITE = os.environ.get("PROOF_SITE", "https://otf-9q0.pages.dev")
LIVE_API = "https://otf-sync.clipping-onyxpointmanagement-net.workers.dev"
LOCAL = "http://127.0.0.1:8787"


def fetch(path):
    request = urllib.request.Request(SITE + path, headers={"user-agent": "proof-screenshots"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def mirror(folder):
    """The page and everything it names, with the worker's address pointed at this server."""
    todo, seen = ["/index.html"], set()
    while todo:
        path = todo.pop()
        if path in seen:
            continue
        seen.add(path)
        try:
            data = fetch("/" if path == "/index.html" else path)
        except Exception as error:
            print("not copied", path, error, flush=True)
            continue
        if path.endswith((".html", ".js", ".css", ".webmanifest", ".json")):
            text = data.decode("utf-8", "replace")
            for name in re.findall(r"[\"'(=](?:\./|/)?(assets/[A-Za-z0-9_.\-]+)", text):
                todo.append("/" + name)
            if path.startswith("/assets/"):
                for name in re.findall(r"[\"']\./([A-Za-z0-9_.\-]+\.(?:js|css))[\"']", text):
                    todo.append("/assets/" + name)
            for name in re.findall(r"(?:href|src)=\"/?([A-Za-z0-9_.\-]+\.(?:png|svg|ico|webmanifest|css|js))\"", text):
                todo.append("/" + name)
            data = text.replace(LIVE_API, LOCAL).encode()
        target = os.path.join(folder, path.lstrip("/"))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "wb") as f:
            f.write(data)
    for root, _, files in os.walk(folder):
        for name in files:
            with open(os.path.join(root, name), "rb") as f:
                if b"workers.dev" in f.read():
                    sys.exit("a live address is left in " + name)
    print("copied", len(seen), "files", flush=True)


def day(offset=0):
    return (datetime.now() + timedelta(days=offset)).strftime("%Y-%m-%d")


def seed():
    """One invented person's week."""
    today = day()
    soon = datetime.now() + timedelta(minutes=95)

    def task(tid, title, **more):
        return {"id": tid, "title": title, "note": "", "priority": "normal", "column": "not_started", "hour": None,
                "repeat": "none", "kind": "check", "date": today, "history": {}, "done": False, "streak": 0,
                "lastDone": None, **more}

    def counter(tid, title, target, count, **more):
        return task(tid, title, repeat="daily", kind="count", target=target, count=count, countDate=today,
                    history={today: count} if count else {}, **more)

    tasks = [
        counter("seed-steps", "Steps", 8000, 0, pillar="Physical"),
        counter("seed-water", "Water (glasses)", 8, 750, waterUnit="ml", pillar="Physical"),
        task("t1", "Send the invoice to Nordwind", priority="mit", column="mit", pillar="Finance"),
        task("t2", "Book physio", priority="high", pillar="Physical"),
        task("h1", "Stretch", repeat="daily", streak=9, lastDone=day(-1), pillar="Physical"),
        task("h2", "Meditate 10 min", repeat="daily", streak=4, lastDone=day(), history={day(): 1}, done=True, pillar="Mental"),
        task("t3", "Ring mum", pillar="Social"),
    ]
    events = [
        {"id": "e1", "title": "Football training", "date": soon.strftime("%Y-%m-%d"), "time": soon.strftime("%H:%M"), "remind": 0},
        {"id": "e2", "title": "Coffee with Mia", "date": day(1), "time": "10:00", "remind": 60},
    ]
    history = [{"date": day(-i), "sleep": 400 + (i * 17) % 70, "hr": 52 + i % 5, "steps": 6200 + (i * 911) % 4800} for i in range(14, 0, -1)]
    log = [{"id": "s%d" % i, "title": title, "secs": secs, "date": day(-i)} for i, (title, secs) in
           enumerate([("Deep work", 5400), ("Gym", 3900), ("Reading", 1800), ("Deep work", 6300)], 1)]
    return {
        "version": 2,
        "finance": {
            "accounts": [{"id": "a1", "name": "Bank card", "currency": "EUR", "type": "bank", "opening": 1840.5},
                         {"id": "a2", "name": "Cash", "currency": "EUR", "type": "cash", "opening": 60}],
            "transactions": [{"id": "x1", "kind": "expense", "amount": 23.9, "accountId": "a1", "category": "Food", "merchant": "Corner Market", "date": day(-1)},
                             {"id": "x2", "kind": "income", "amount": 950, "accountId": "a1", "category": "Salary", "merchant": "Nordwind", "date": day(-3)}],
            "crypto": [], "other": 0, "liabilities": 0, "subscriptions": [],
        },
        "planner": {"tasks": tasks, "events": events},
        "life": {"goals": [{"id": "g1", "label": "Half marathon", "date": day(110)}]},
        "health": {"ringHistory": history},
        "timerLog": log,
        "checkins": {day(-1): {"scores": {"Finance": 7, "Social": 7, "Physical": 8, "Mental": 7}, "mood": 4, "note": ""}},
        "wallets": [], "timer": None, "water": {"lastLog": None, "intervalMin": 90},
    }


STATE = {"snapshot": None, "rev": 1, "cmds": {}}


class Handler(BaseHTTPRequestHandler):
    folder = "."

    def reply(self, status, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(data)))
        self.send_header("cache-control", "no-store")
        self.end_headers()
        if status != 204:
            self.wfile.write(data)

    def body(self):
        try:
            return json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        except ValueError:
            return {}

    def wrap(self):
        if STATE["snapshot"] is None:
            STATE["snapshot"] = seed()
        return {"updatedAt": int(datetime.now().timestamp() * 1000), "rev": "r%d" % STATE["rev"], "hist": [], "marks": {},
                "snapshot": STATE["snapshot"]}

    def notify(self, *args):
        subprocess.run(["xcrun", "simctl", "spawn", os.environ["PROOF_UDID"], "notifyutil", *args], check=False, timeout=30)

    def helper(self, path, body):
        """What a test cannot do from inside the simulator."""
        if path == "/_face":
            if body.get("enrol"):
                self.notify("-s", "com.apple.BiometricKit.enrollmentChanged", "1")
                self.notify("-p", "com.apple.BiometricKit.enrollmentChanged")
            else:
                self.notify("-p", "com.apple.BiometricKit_Sim.pearl.match")
        elif path in ("/_shot", "/_simshot"):
            folder = os.environ.get("PROOF_SHOTS", ".")
            name = re.sub(r"[^A-Za-z0-9_-]", "-", str(body.get("name", "shot")))
            if path == "/_simshot":
                subprocess.run(["xcrun", "simctl", "io", os.environ["PROOF_UDID"], "screenshot",
                                os.path.join(folder, name + ".png")], check=False, timeout=60)
                return {"ok": True}
            with open(os.path.join(folder, name + ".png"), "wb") as f:
                f.write(base64.b64decode(body.get("png", "")))
        elif path == "/_down":
            STATE["down"] = bool(body.get("on"))
        elif path == "/_page":
            STATE["page"] = body
        elif path == "/_pageget":
            return STATE.get("page", {})
        elif path == "/_event":
            soon = datetime.now() + timedelta(minutes=int(body.get("minutes", 2)))
            self.wrap()["snapshot"]["planner"]["events"].append(
                {"id": "e%d" % STATE["rev"], "title": str(body.get("title", "Football training")),
                 "date": soon.strftime("%Y-%m-%d"), "time": soon.strftime("%H:%M"), "remind": 0})
            STATE["rev"] += 1
            return {"time": soon.strftime("%H:%M")}
        return {"ok": True}

    def do_GET(self):
        path, _, query = self.path.partition("?")
        if STATE.get("down"):
            # As with no network: the connection ends with no answer.
            self.close_connection = True
            return
        if path == "/state":
            return self.reply(200, self.wrap())
        if path == "/rev":
            have = re.search(r"have=([^&]*)", query)
            current = "r%d" % STATE["rev"]
            return self.reply(204, b"") if have and have.group(1) == current else self.reply(200, {"rev": current})
        if path == "/cmds":
            return self.reply(200, {"cmds": list(STATE["cmds"].values())})
        name = "index.html" if path == "/" else path.lstrip("/")
        target = os.path.realpath(os.path.join(self.folder, name))
        if target.startswith(os.path.realpath(self.folder) + os.sep) and os.path.isfile(target) and name != "sw.js":
            kinds = {"html": "text/html", "js": "text/javascript", "css": "text/css", "png": "image/png", "svg": "image/svg+xml",
                     "webmanifest": "application/manifest+json", "json": "application/json", "woff2": "font/woff2"}
            with open(target, "rb") as f:
                return self.reply(200, f.read(), kinds.get(name.rsplit(".", 1)[-1], "application/octet-stream"))
        self.reply(404, {})

    def do_PUT(self):
        body = self.body()
        if self.path.startswith("/state") and isinstance(body.get("snapshot"), dict):
            STATE["snapshot"] = body["snapshot"]
            STATE["rev"] += 1
            return self.reply(200, {"ok": True, "rev": "r%d" % STATE["rev"]})
        self.reply(200, {"ok": True})

    def do_POST(self):
        path = self.path.split("?")[0]
        body = self.body()
        if path.startswith("/_"):
            return self.reply(200, self.helper(path, body))
        snap = self.wrap()["snapshot"]
        if path == "/cmd":
            for c in body.get("cmds", []):
                STATE["cmds"][c["id"]] = c
            return self.reply(200, {"ok": True, "accepted": [c["id"] for c in body.get("cmds", [])]})
        if path == "/cmds/ack":
            for cid in body.get("ids", []):
                STATE["cmds"].pop(cid, None)
        if path == "/ingest":
            at = datetime.now().astimezone().isoformat()
            steps = body.get("steps")
            if isinstance(steps, (int, float)):
                for t in snap["planner"]["tasks"]:
                    if t["id"] == "seed-steps":
                        t.update(syncedCount=steps, syncedAt=at, syncedSrc="healthkit")
            snap["ring"] = {"steps": steps, "hr": body.get("hr"), "sleep": body.get("sleep"), "at": at, "source": body.get("source", "health")}
            STATE["rev"] += 1
        self.reply(200, {"ok": True})

    def do_OPTIONS(self):
        self.reply(204, b"")

    def log_message(self, fmt, *args):
        print(self.command, self.path.split("?")[0], args[1] if len(args) > 1 else "", flush=True)


class Server(ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "localhost", self.server_address[1]


if __name__ == "__main__":
    Handler.folder = sys.argv[1]
    if os.environ.get("PROOF_SHOTS"):
        os.makedirs(os.environ["PROOF_SHOTS"], exist_ok=True)
    mirror(Handler.folder)
    Server(("127.0.0.1", 8787), Handler).serve_forever()
