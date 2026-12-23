#!/usr/bin/env python3
"""A small local site for LiveSiteTests: real redirects, cookies, downloads and crashes, on this Mac only."""
import http.server
import os
import signal
import sys
import time
import urllib.parse

ARTICLE = "<!doctype html><title>Article</title><p>Some words</p><a id=link href=/other>Other</a>"


class Site(http.server.BaseHTTPRequestHandler):
    def reply(self, body, status=200, **headers):
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        for name, value in ({"Content_Type": "text/html; charset=utf-8"} | headers).items():
            self.send_header(name.replace("_", "-"), value)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        match url.path:
            case "/article": self.reply(ARTICLE)
            case "/other": self.reply("<!doctype html><p>Some words</p>")
            case "/moved": self.reply("", 302, Location="/article")
            case "/scripted": self.reply("<!doctype html><script>location.replace('/article')</script>")
            case "/refresh": self.reply("<!doctype html><meta http-equiv=refresh content='0;url=/article'>")
            case "/slow": self.reply("<!doctype html><p>Some words</p><img src=/late>")
            case "/late":
                time.sleep(4)
                self.reply("", 404)
            case "/frame": self.reply("<!doctype html><p>Some words</p><iframe src=/frame-file></iframe>")
            case "/file" | "/frame-file":
                self.reply("PK", Content_Type="application/zip", Content_Disposition="attachment; filename=a.zip")
            case "/sign-in": self.reply("in", Set_Cookie="session=1; Max-Age=600; Path=/")
            case "/who": self.reply("signed in" if "session=1" in self.headers.get("Cookie", "") else "signed out")
            case "/missing": self.reply("<!doctype html><p>No such page</p>", 404)
            case "/kill":
                pid = int(urllib.parse.parse_qs(url.query)["pid"][0])
                # Only ever a web page's process.
                name = os.popen(f"ps -p {pid} -o comm=").read()
                if "WebContent" in name: os.kill(pid, signal.SIGKILL)
                self.reply(name)
            case _: self.reply("", 404)

    def log_message(self, *_): pass


if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Site).serve_forever()
