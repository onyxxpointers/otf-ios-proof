#!/usr/bin/env python3
"""Local stand-in for the dashboard page and the sync worker, used by UI tests only."""
import json
import socketserver
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOG = []
MODE = {"cmd": 404}

PAGE = b"""<!doctype html><meta name=viewport content="width=device-width">
<body style="font:20px sans-serif;padding-top:80px">
<h1>stub dashboard</h1><button style="font-size:24px" onclick="remind(['a', 'b'])">Two reminders</button><button style="font-size:24px" onclick="remind(['b'])">One reminder</button><button style="font-size:24px" onclick="startTimer()">Start timer</button><button style="font-size:24px" onclick="window.webkit.messageHandlers.otfNative.postMessage({cmd:'renew'})">Open renewal</button><button style="font-size:24px" onclick="window.webkit.messageHandlers.otfNative.postMessage({cmd:'icons'})">App icon</button><br><button style="font-size:24px" onclick="shareFile()">Share a file</button><button style="font-size:24px" onclick="copyText()">Copy text</button><p id=info>info: waiting</p><p id=cmds>pulls: 0</p>
<script>
const send = m => window.webkit.messageHandlers.otfNative.postMessage(m);
// Takes a payment the way the site does: it waits in the address while locked, is taken off it
// once read, and opens a sheet.
let unlocked = null;
window.otfNativeOpen = (what, q) => { fetch('/open', {method: 'POST', body: JSON.stringify({what, q})}); location.hash = 'pay?' + q; };
function button(label, act) {
  const b = document.createElement('button');
  b.textContent = label; b.style.fontSize = '24px';
  b.onclick = () => { b.remove(); act(); };
  document.body.prepend(b);
}
function readPay() {
  if (!unlocked || !location.hash.startsWith('#pay?')) return;
  const q = location.hash.slice(5);
  history.replaceState({}, '', location.pathname + location.search);
  fetch('/taken', {method: 'POST', body: JSON.stringify({q})});
  document.documentElement.classList.add('has-overlay');
  button('Close form', () => { document.documentElement.classList.remove('has-overlay'); });
}
addEventListener('hashchange', readPay);
addEventListener('DOMContentLoaded', async () => {
  unlocked = !(await (await fetch('/_remote')).json()).locked;
  if (!unlocked) button('Unlock', () => { unlocked = true; readPay(); });
  readPay();
});
window.otfNativeScheduled = r => fetch('/scheduled', {method: 'POST', body: JSON.stringify(r)});
// Sends what the site sends, and only to an app that says it can schedule.
function remind(ids) {
  if (!(window.otfNativeCaps || []).includes('reminders')) return;
  const at = Math.floor(Date.now() / 60000) * 60 + 2 * 86400;
  send({cmd: 'reminders', v: 1, items: ids.map(id => ({id: 'otf.rem.' + id, at, title: 'Stub ' + id, body: 'Starts at 18:00.'}))});
}
// Hands a file to the person the two ways a page can: the share sheet and the clipboard.
const report = r => fetch('/export', {method: 'POST', body: JSON.stringify(r)});
function shareFile() {
  const file = new File(['{"stub":true}'], 'stub-export.json', {type: 'application/json'});
  const can = !!(navigator.canShare && navigator.canShare({files: [file]}));
  report({can, secure: isSecureContext});
  if (can) navigator.share({files: [file]}).then(() => report({how: 'shared'}), e => report({how: e.name}));
}
function copyText() {
  new Promise(done => done(navigator.clipboard.writeText('stub'))).then(() => report({how: 'copied'}), e => report({how: e.name}));
}
function startTimer() {
  localStorage.setItem('planner', JSON.stringify({tasks: [{id: 'a', title: 'Stub session'}, {id: 'b', title: 'Second session'}]}));
  localStorage.setItem('otfTimer', JSON.stringify({taskId: 'a', startedAt: Date.now()}));
  send({cmd: 'timerStart', title: 'Stub session'});
}
// Stands in for a sync on return: another device's change is stored and no message is sent.
window.addEventListener('focus', async () => {
  const change = (await (await fetch('/_remote')).json()).timer;
  if (change === 'other') localStorage.setItem('otfTimer', JSON.stringify({taskId: null, title: 'Second session', startedAt: Date.now() - 600000}));
  if (change === 'none') localStorage.setItem('otfTimer', 'null');
});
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
        elif self.path == "/_remote":
            self.reply(200, json.dumps({"timer": MODE.get("timer"), "locked": MODE.get("locked")}).encode())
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
            # A locked page holds only for the call that asks for it.
            MODE.pop("locked", None)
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
