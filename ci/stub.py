#!/usr/bin/env python3
"""Local stand-in for the dashboard page and the sync worker, used by UI tests only."""
import json
import socketserver
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOG = []
MODE = {"cmd": 404}

PAGE = b"""<!doctype html><meta name=viewport content="width=device-width">
<body style="font:20px sans-serif;padding-top:80px">
<h1>stub dashboard</h1><button style="font-size:24px" onclick="window.webkit.messageHandlers.otfNative.postMessage({cmd:'renew'})">Open renewal</button><p id=info>info: waiting</p><p id=cmds>pulls: 0</p>
<script>
let n = 0;
localStorage.removeItem('otfSync');
window.otfNativeCmds = () => { document.getElementById('cmds').textContent = 'pulls: ' + (++n > 0 ? 'some' : 0); };
window.otfNativeProfile = p => {
  const ok = p.profileExpiresAt === null && typeof p.appGroup === 'string';
  document.getElementById('info').textContent = 'info: ' + (ok ? 'bridge-ok' : JSON.stringify(p));
};
window.webkit.messageHandlers.otfNative.postMessage({cmd: 'profileInfo'});
</script>"""


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body, kind="application/json"):
        self.send_response(status)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/_log":
            self.reply(200, json.dumps(LOG).encode())
        elif self.path.split("?")[0] == "/":
            self.reply(200, PAGE, "text/html")
        else:
            self.reply(404, b"{}")

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        try:
            body = json.loads(raw or b"{}")
        except ValueError:
            body = None
        if self.path == "/_mode":
            MODE.update(body)
            LOG.clear()
            return self.reply(200, b"{}")
        status = MODE["cmd"] if self.path == "/cmd" else 200
        LOG.append({"path": self.path, "code": self.headers.get("x-sync-code"), "body": body, "status": status})
        if self.path == "/cmd":
            ids = [c["id"] for c in body.get("cmds", [])]
            return self.reply(status, json.dumps({"ok": status == 200, "accepted": ids if status == 200 else []}).encode())
        self.reply(200, b'{"ok":true}')

    def log_message(self, fmt, *args):
        print(self.command, self.path.split("?")[0], args[1] if len(args) > 1 else "", flush=True)


class Server(ThreadingHTTPServer):
    def server_bind(self):
        # HTTPServer resolves its own host name here, which can stall for a long time on CI Macs.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "localhost", self.server_address[1]


if __name__ == "__main__":
    Server(("127.0.0.1", 8787), Handler).serve_forever()
