#!/usr/bin/env python3
"""A stand-in for the parts of Karakeep's API that papers use, over https on this Mac, for LivePaperTests.

It holds one bookmark per way of saving a paper and refuses what Karakeep refuses:
    python3 scripts/paper-server.py PORT CERT KEY SAMPLE.pdf
"""
import json, ssl, sys
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port, cert, key, sample = int(sys.argv[1]), *sys.argv[2:5]
LINK = {"description", "author", "publisher", "datePublished"}
files = {"upload": open(sample, "rb").read()}


def bookmark(id, content, assets=()):
    return {"id": id, "createdAt": "2026-12-01T10:00:00.000Z", "title": None, "archived": False, "favourited": False,
            "note": None, "summary": None, "tags": [], "content": content, "assets": list(assets)}


def link(id, url): return bookmark(id, {"type": "link", "url": url, "crawlStatus": "success"})


def pdf(id, asset, name, source=None):
    return bookmark(id, {"type": "asset", "assetType": "pdf", "assetId": asset, "fileName": name, "sourceUrl": source},
                    [{"id": asset, "assetType": "bookmarkAsset", "fileName": name, "size": len(files["upload"])}])


store = {b["id"]: b for b in [
    link("abs", "https://arxiv.org/abs/1706.03762"), link("html", "https://arxiv.org/html/1412.6980"),
    pdf("pdf", "upload", "1706.03762", "https://arxiv.org/pdf/1706.03762"), pdf("file", "upload", "scan.pdf")]}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass

    def reply(self, status, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def body(self): return self.rfile.read(int(self.headers.get("Content-Length", 0)))

    def found(self): return store.get(self.path.split("/")[4].split("?")[0])

    def do_GET(self):
        if self.path.startswith("/api/assets/"):
            data = files.get(self.path.split("/")[-1])
            return self.reply(200, data, "application/pdf") if data else self.reply(404, {})
        if self.path.startswith("/api/v1/bookmarks/"):
            found = self.found()
            return self.reply(200, found) if found else self.reply(404, {})
        if self.path.startswith("/api/v1/bookmarks"):
            return self.reply(200, {"bookmarks": list(store.values()), "nextCursor": None})
        if self.path.startswith("/api/v1/users/me/stats"):
            return self.reply(200, dict.fromkeys(
                ["numBookmarks", "numFavorites", "numArchived", "numTags", "numLists", "numHighlights"], 0))
        for name in ("lists", "tags"):
            if self.path.startswith("/api/v1/" + name): return self.reply(200, {name: [], "nextCursor": None})
        self.reply(404, {})

    def do_PATCH(self):
        found, change = self.found(), json.loads(self.body())
        if found["content"]["type"] != "link" and LINK & set(change):
            return self.reply(400, {"message": "Attempting to set link attributes for non-link type bookmark"})
        for name, value in change.items(): (found["content"] if name in LINK else found)[name] = value
        self.reply(200, found)

    def do_POST(self):
        data = self.body()
        if self.path == "/api/v1/assets":
            head = f"Content-Type: {self.headers['Content-Type']}\r\n\r\n".encode()
            part = BytesParser().parsebytes(head + data).get_payload()[0]
            content = part.get_payload(decode=True)
            if not content.startswith(b"%PDF"): return self.reply(400, {"error": "Unsupported asset type"})
            id = f"up{len(files)}"
            files[id] = content
            names[id] = part.get_filename()
            return self.reply(200, {"assetId": id, "contentType": "application/pdf", "size": len(content), "fileName": names[id]})
        asset = json.loads(data)
        self.found()["assets"].append({**asset, "fileName": names[asset["id"]], "size": len(files[asset["id"]])})
        self.reply(201, asset)


names = {}
server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(cert, key)
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
