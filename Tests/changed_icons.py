#!/usr/bin/env python3
"""A site that changes its icon is worn with the new one on its next load,
without waiting out the days an icon is kept.

Build first (`./build.sh`), then `python3 Tests/changed_icons.py`. It uses
the split suite's harness: started hidden, no window made or shown,
everything removed afterwards. Search is dark. A page first declares one
blue PNG for both looks; then it declares a green one for the dark look
beside it (as cleared.razegrowth.com did), and loading it again wears the
green. Loading it once more, with nothing changed, asks for no icon again.
"""
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
from arc_icons import png  # noqa: E402
from sub_path_icons import bluish, greenish, icon, wait  # noqa: E402

sv.use("changed-icons")
BLUE = png((40, 90, 220), side=64)
GREEN = png((40, 200, 60), side=64)
asked = []
state = {"both": False}


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        asked.append(self.path)
        kind, body, status = "text/html", b"", 200
        if self.path == "/":
            links = b"<link rel=icon sizes=64x64 href='/blue.png'>"
            if state["both"]:
                links = (b"<link rel=icon sizes=64x64 href='/blue.png' media='(prefers-color-scheme: light)'>"
                         b"<link rel=icon sizes=64x64 href='/green.png' media='(prefers-color-scheme: dark)'>")
            body = b"<!doctype html><title>site</title>" + links + b"<p>site"
        elif self.path == "/blue.png":
            kind, body = "image/png", BLUE
        elif self.path == "/green.png":
            kind, body = "image/png", GREEN
        else:
            status = 404
        self.send_response(status); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


def serve():
    s = ThreadingHTTPServer(("127.0.0.1", 0), Site); threading.Thread(target=s.serve_forever, daemon=True).start(); return s.server_port


def icons_asked(): return [p for p in asked if p.endswith(".png")]


t = sv.T()
try:
    sv.setup()
    subprocess.run(["defaults", "write", sv.SUITE, "look", "-string", "dark"])
    sv.launch()
    port = serve()
    url = f"http://127.0.0.1:{port}/"
    tab = sv.cmd({"do": "open", "url": url})["id"]
    t.ok("first load: the one PNG is worn: blue", bluish(wait(tab, bluish)), icon(tab))

    state["both"] = True
    sv.cmd({"do": "go", "id": tab, "url": url})
    t.ok("the page now declares a dark icon: loaded again, it's worn: green", greenish(wait(tab, greenish)), icon(tab))

    before = len(icons_asked())
    sv.cmd({"do": "go", "id": tab, "url": url})
    time.sleep(3)
    t.ok("loaded once more, unchanged: no icon is asked for again", len(icons_asked()) == before, icons_asked())
    t.ok("and it still wears the green", greenish(icon(tab)), icon(tab))
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
