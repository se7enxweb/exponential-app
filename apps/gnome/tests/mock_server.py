#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""A stand-in Exponential installation for the tests and the screenshots: the core content API with ETags, the
feature sets health, notifications, cache and operations, GraphQL (Session, ContentVersion, the content mutations,
UploadImage) and the OAuth token end point. Recorded shapes of the kernel's answers; never a live site.

Usage: mock_server.py [port]   (0 = any free port; the port is printed on the first line)
Tokens: "good" is a valid access token, "expired" answers 401 expired_token, refresh token "r1" gives "good".
"""
import hashlib
import json
import struct
import sys
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

SCHEMA = "da5fb4df49c5"
BASE = None  # set at start: http://127.0.0.1:<port>


def png(w, h, top, bottom):
    rows = []
    for y in range(h):
        t = y / max(1, h - 1)
        c = bytes(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        rows.append(b"\x00" + c * w)
    raw = zlib.compress(b"".join(rows), 9)

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b"")


IMAGES = {
    "hero": png(960, 360, (31, 95, 214), (14, 159, 143)),
    "forest": png(640, 400, (34, 85, 51), (160, 200, 120)),
    "sea": png(640, 400, (20, 60, 140), (150, 200, 240)),
    "dawn": png(640, 400, (240, 140, 80), (250, 220, 160)),
    "stone": png(640, 400, (90, 90, 100), (200, 200, 205)),
}


def image(name, alt):
    url = "%s/img/%s.png" % (BASE, name)
    return {"alt": alt, "url": url, "width": 640, "height": 400, "mimeType": "image/png", "focalPoint": None,
            "variations": [{"alias": a, "url": url, "width": 640, "height": 400, "mimeType": "image/png"}
                           for a in ("small", "medium", "large", "original")]}


def location(lid, parent, path):
    return {"id": lid, "remoteId": "loc%d" % lid, "parentId": parent, "contentId": lid + 100, "depth": path.count("/") - 1,
            "pathString": path, "priority": 0, "hidden": False, "invisible": False, "urlAlias": None,
            "href": "%s/api/content/v1/locations/%d" % (BASE, lid), "childrenHref": "%s/api/content/v1/locations/%d/children" % (BASE, lid)}


def content(lid, parent, path, cls, cls_name, name, fields, published="2026-12-01T09:00:00+00:00"):
    return {"id": lid + 100, "remoteId": "r%d" % lid, "classIdentifier": cls, "className": cls_name, "name": name,
            "language": "eng-GB", "languages": ["eng-GB", "ger-DE"] if lid == 61 else ["eng-GB"], "mainLanguage": "eng-GB",
            "published": published, "modified": published, "ownerId": 14, "sectionId": 1, "mainLocationId": lid,
            "url": "https://demo.exponential.earth/%s" % name.lower().replace(" ", "-"), "location": location(lid, parent, path),
            "href": "%s/api/content/v1/content/%d" % (BASE, lid + 100), "fields": fields}


def rich(html, text):
    return {"html": html, "text": text, "xml": None, "links": []}


def tree():
    root = content(2, 1, "/1/2/", "frontpage", "Frontpage", "Exponential Demo", {
        "name": "Exponential Demo", "image": image("hero", ""),
        "intro": rich("<p>Content for every screen.</p>", "Content for every screen.")})
    articles = [
        content(61, 2, "/1/2/61/", "article", "Article", "Walking the Coast Path", {
            "title": "Walking the Coast Path",
            "intro": rich("<p>Three days, 64 kilometres and a lot of wind.</p>", "Three days, 64 kilometres and a lot of wind."),
            "image": image("sea", "Waves below the cliffs at dawn"),
            "body": rich("<h2>Day one</h2><p>We started at <strong>Porthcurno</strong> with the tide going out. "
                         "The path climbs at once, and the view is <em>worth every step</em>.</p>"
                         "<ul><li>Water: 2 litres each</li><li>Map: OS Explorer 102</li><li>Shoes: broken in</li></ul>"
                         "<blockquote><p>The sea is never the same twice.</p></blockquote>"
                         "<h3>Times</h3><table><tr><th>Stage</th><th>Hours</th></tr><tr><td>Porthcurno – Lamorna</td><td>3.5</td></tr>"
                         "<tr><td>Lamorna – Mousehole</td><td>1.5</td></tr></table>"
                         "<p>More on <a href=\"https://exponential.earth\">exponential.earth</a>.</p>",
                         "Day one. We started at Porthcurno with the tide going out."),
            "tags": ["walking", "coast", "travel"]}),
        content(62, 2, "/1/2/62/", "article", "Article", "Forest Mornings", {
            "title": "Forest Mornings", "image": image("forest", "Sunlight through beech trees"),
            "intro": rich("<p>Why the best hour is the first one.</p>", "Why the best hour is the first one."),
            "body": rich("<p>Quiet.</p>", "Quiet.")}, "2026-12-08T07:30:00+00:00"),
        content(63, 2, "/1/2/63/", "folder", "Folder", "Guides", {"name": "Guides"}, "2026-11-20T12:00:00+00:00"),
        content(64, 2, "/1/2/64/", "article", "Article", "Stone and Light", {
            "title": "Stone and Light", "image": image("stone", "A dry stone wall in evening light"),
            "intro": rich("<p>Notes from a workshop.</p>", "Notes from a workshop."),
            "body": rich("<p>Stone.</p>", "Stone.")}, "2026-12-12T16:00:00+00:00"),
        content(65, 2, "/1/2/65/", "article", "Article", "Before Sunrise", {
            "title": "Before Sunrise", "image": image("dawn", "The sky turning orange over a field"),
            "intro": rich("<p>Getting up at five, for a week.</p>", "Getting up at five, for a week."),
            "body": rich("<p>Dawn.</p>", "Dawn.")}, "2026-12-14T05:10:00+00:00"),
    ]
    return root, articles


CLASSES = {"items": [
    {"identifier": "frontpage", "name": "Frontpage", "description": None, "schema": "", "graphqlType": "Frontpage", "container": True,
     "fields": [{"identifier": "name", "name": "Name", "datatype": "ezstring", "required": True, "translatable": True, "searchable": True},
                {"identifier": "image", "name": "Image", "datatype": "ezimage", "required": False, "translatable": True, "searchable": False},
                {"identifier": "intro", "name": "Intro", "datatype": "ezxmltext", "required": False, "translatable": True, "searchable": True}],
     "itemsHref": ""},
    {"identifier": "article", "name": "Article", "description": "A text with images", "schema": "", "graphqlType": "Article", "container": False,
     "fields": [{"identifier": "title", "name": "Title", "datatype": "ezstring", "required": True, "translatable": True, "searchable": True},
                {"identifier": "intro", "name": "Intro", "datatype": "ezxmltext", "required": True, "translatable": True, "searchable": True},
                {"identifier": "image", "name": "Image", "datatype": "ezimage", "required": False, "translatable": True, "searchable": False},
                {"identifier": "body", "name": "Body", "datatype": "ezxmltext", "required": False, "translatable": True, "searchable": True},
                {"identifier": "publish_date", "name": "Publish date", "datatype": "ezdatetime", "required": False, "translatable": False, "searchable": False},
                {"identifier": "enable_comments", "name": "Enable comments", "datatype": "ezboolean", "required": False, "translatable": False, "searchable": False},
                {"identifier": "tags", "name": "Tags", "datatype": "ezkeyword", "required": False, "translatable": True, "searchable": True}],
     "itemsHref": ""},
    {"identifier": "folder", "name": "Folder", "description": None, "schema": "", "graphqlType": "Folder", "container": True,
     "fields": [{"identifier": "name", "name": "Name", "datatype": "ezstring", "required": True, "translatable": True, "searchable": True}],
     "itemsHref": ""},
], "schemaHash": SCHEMA}

VERSION = {"api": 1, "apiVersions": [1], "openapi": {"href": "/api/openapi.json"}, "schemaHash": SCHEMA,
           "graphql": {"enabled": True}, "kernel": "6.0.15", "siteaccess": "site", "classes": 3}

OPERATIONS = {"sets": [{"set": s, "description": "", "version": "1", "operations": 1}
                       for s in ("health", "operations", "notifications", "cache", "access")],
              "operations": [{"id": i} for i in ("health.live", "health.ready", "health.status", "notifications.list",
                                                  "notifications.unreadCount", "notifications.markRead", "notifications.markAllRead",
                                                  "notifications.dismiss", "cache.status", "cache.purge", "access.check",
                                                  "access.capabilities", "operations.list")]}

HEALTH = {"status": "ok", "kernel": "6.0.15", "php": "8.5.13", "siteaccess": "site",
          "checks": [{"name": "database", "ok": True, "ms": 0.4}, {"name": "var", "ok": True, "ms": 0},
                     {"name": "cache", "ok": True, "ms": 0.1}, {"name": "storage", "ok": True, "ms": 0.2},
                     {"name": "search", "ok": True, "ms": 1.8}]}

NOTIFICATIONS = [
    {"id": 3, "type": "workflow.stage_entered", "label": "Review", "source": "expworkflow", "reference": "57",
     "created": "2026-12-16T08:20:00Z", "read": False, "title": "“Forest Mornings” waits for your review",
     "text": "Stage: editorial review", "url": "/forest-mornings"},
    {"id": 2, "type": "content.published", "label": "Published", "source": "kernel", "reference": "61",
     "created": "2026-12-15T17:02:00Z", "read": False, "title": "“Walking the Coast Path” was published", "text": "by Ada", "url": ""},
    {"id": 1, "type": "search.saved_matched", "label": "Saved search", "source": "search", "reference": "",
     "created": "2026-12-12T09:00:00Z", "read": True, "title": "3 new results for “coast”", "text": "", "url": ""},
]

STATE = {"published": {161: 4}}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def token(self):
        a = self.headers.get("Authorization", "")
        return a[7:] if a.startswith("Bearer ") else None

    def send(self, status, body, ctype="application/json", extra=None):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Request-Id", "req%04d" % (int(time.time() * 1000) % 10000))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def problem(self, status, code, title):
        self.send(status, {"type": "about:blank", "title": title, "status": status, "code": code}, "application/problem+json")

    def answer(self, body):
        data = json.dumps(body).encode()
        etag = '"%s"' % hashlib.sha1(data).hexdigest()[:16]
        if self.headers.get("If-None-Match") == etag:
            self.send_response(304)
            self.send_header("ETag", etag)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send(200, data, extra={"ETag": etag, "X-Exponential-Schema": SCHEMA})

    def do_GET(self):
        u = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        p = u.path
        if p.startswith("/img/"):
            name = p[5:].replace(".png", "")
            return self.send(200, IMAGES.get(name, IMAGES["stone"]), "image/png")
        if p == "/disabled/api/content/v1/version":
            return self.problem(404, "DISABLED", "The content API is switched off")
        if p == "/plain/api/content/v1/version":
            return self.send(404, b"<html><body>Not found</body></html>", "text/html")
        if not p.startswith("/api/content/v1"):
            return self.problem(404, "not_found", "Not found")
        p = p[len("/api/content/v1"):]
        if self.token() == "expired":
            return self.problem(401, "expired_token", "The access token expired")
        root, articles = tree()
        by_loc = {c["mainLocationId"]: c for c in [root] + articles}
        signed_in = self.token() == "good"
        if p == "/version":
            return self.answer(VERSION)
        if p == "/classes":
            return self.answer(CLASSES)
        if p == "/resolve":
            return self.answer(root) if q.get("path", "/") == "/" else self.problem(404, "not_found", "Not found")
        if p.startswith("/locations/"):
            parts = p.split("/")
            lid = int(parts[2])
            if len(parts) == 3:
                return self.answer(by_loc[lid]) if lid in by_loc else self.problem(404, "not_found", "Not found")
            items = [c for c in articles if c["location"]["parentId"] == lid]
            if q.get("sort") == "name":
                items.sort(key=lambda c: c["name"])
            limit, offset = int(q.get("limit", 25)), int(q.get("offset", 0))
            return self.answer({"items": items[offset:offset + limit], "total": len(items), "limit": limit, "offset": offset,
                                "nextCursor": None, "links": {"self": self.path, "next": None, "prev": None}})
        if p.startswith("/content/"):
            cid = int(p.split("/")[2])
            for c in [root] + articles:
                if c["id"] == cid:
                    return self.answer(c)
            return self.problem(404, "not_found", "Not found")
        if p == "/search":
            words = q.get("q", "").lower()
            items = [c for c in articles if words in c["name"].lower()]
            if q.get("class"):
                items = [c for c in items if c["classIdentifier"] in q["class"].split(",")]
            return self.answer({"items": items, "total": len(items), "limit": 25, "offset": 0, "nextCursor": None,
                                "links": {"self": self.path, "next": None, "prev": None}})
        if p == "/operations":
            return self.answer(OPERATIONS if signed_in else {"sets": [], "operations": []})
        if not signed_in:
            return self.problem(403, "access_denied", "Access denied")
        if p == "/health/status":
            return self.answer(HEALTH)
        if p == "/notifications/unread-count":
            return self.answer({"unread": sum(1 for n in NOTIFICATIONS if not n["read"])})
        if p == "/notifications/notifications":
            items = [n for n in NOTIFICATIONS if not (q.get("state") == "unread" and n["read"])]
            return self.answer({"items": items, "total": len(items), "unread": sum(1 for n in NOTIFICATIONS if not n["read"]),
                                "offset": 0, "limit": 50})
        if p == "/cache/status":
            return self.answer({"http": {"enabled": True, "hits": 9120, "misses": 880, "stores": 870, "servers": 2,
                                         "since": "2026-12-01T00:00:00Z"},
                                "responses": {"entries": 412, "bytes": 3355443, "lastExpiry": "2026-12-15T22:00:00Z"}})
        if p.startswith("/access/check"):
            return self.answer({"functions": {f: "yes" for f in q.get("functions", "").split(",")}})
        if p.startswith("/access/capabilities"):
            return self.answer({"nodes": [{"nodeId": int(q.get("nodeIds", "2").split(",")[0]), "createClasses": ["article", "folder"]}]})
        return self.problem(404, "not_found", "Not found")

    def body(self):
        n = int(self.headers.get("Content-Length", 0))
        return self.rfile.read(n) if n else b""

    def do_DELETE(self):
        if self.token() != "good":
            return self.problem(401, "invalid_token", "No token")
        self.answer({"dismissed": True})

    def do_POST(self):
        u = urlparse(self.path)
        raw = self.body()
        if u.path == "/api/auth/v1/oauth/token":
            form = {k: v[0] for k, v in parse_qs(raw.decode()).items()}
            if form.get("grant_type") == "refresh_token" and form.get("refresh_token") == "r1":
                return self.send(200, {"access_token": "good", "refresh_token": "r2", "expires_in": 3600, "token_type": "bearer"})
            if form.get("grant_type") == "authorization_code" and form.get("code") == "c1" and len(form.get("code_verifier", "")) >= 43:
                return self.send(200, {"access_token": "good", "refresh_token": "r1", "expires_in": 3600, "token_type": "bearer"})
            return self.send(400, {"error": "invalid_grant", "error_description": "The grant is not valid."})
        if u.path.startswith("/api/content/v1/"):
            if self.token() == "expired":
                return self.problem(401, "expired_token", "The access token expired")
            if self.token() != "good":
                return self.problem(403, "access_denied", "Access denied")
            if u.path.endswith("/cache/purge"):
                data = json.loads(raw or b"{}")
                if not data.get("all") and not data.get("tags"):
                    return self.problem(422, "invalid", "Name the tags to purge, or all: true.")
                return self.answer({"dryRun": False, "http": "tags", "responses": "expired", "tags": data.get("tags", []), "all": bool(data.get("all"))})
            return self.answer({"changed": 1, "unread": 0})
        if u.path == "/api/graphql":
            if self.token() == "expired":
                return self.problem(401, "expired_token", "The access token expired")
            ctype = self.headers.get("Content-Type", "")
            if ctype.startswith("multipart/form-data"):
                files = raw.count(b'filename="')
                ops = raw.split(b'name="operations"', 1)[1].split(b"\r\n\r\n", 1)[1].split(b"\r\n--", 1)[0]
                req = json.loads(ops)
                req["_files"] = files
            else:
                req = json.loads(raw)
            return self.graphql(req)
        self.problem(404, "not_found", "Not found")

    def graphql(self, req):
        op = req.get("operationName")
        v = req.get("variables") or {}
        good = self.token() == "good"

        def err(code, message):
            return self.send(200, {"errors": [{"message": message, "extensions": {"code": code}}], "data": None})

        if op == "Session":
            user = {"id": 14, "login": "ada", "name": "Ada Lovelace", "anonymous": False, "signedInBy": "oauth"} if good else \
                   {"id": 10, "login": "anonymous", "name": "Anonymous User", "anonymous": True, "signedInBy": None}
            return self.send(200, {"data": {"currentUser": user,
                                            "siteaccess": {"name": "site", "languages": ["eng-GB", "ger-DE"], "rootNodeId": 2, "schemaHash": SCHEMA},
                                            "translations": [{"code": "eng-GB", "name": "English"}, {"code": "ger-DE", "name": "German"}]}})
        if not good:
            return err("UNAUTHENTICATED", "Sign in to do this.")
        if op == "ContentVersion":
            return self.send(200, {"data": {"content": {
                "id": v["id"], "remoteId": "r", "name": "Walking the Coast Path", "classIdentifier": "article", "currentVersion": 4,
                "language": "eng-GB", "languages": ["eng-GB"], "mainLanguage": "eng-GB", "url": "", "urlAlias": "",
                "mainLocation": {"id": 61, "parentId": 2, "pathString": "/1/2/61/", "hidden": False, "invisible": False},
                "locations": [], "formFields": [
                    {"identifier": "title", "name": "Title", "datatype": "ezstring", "required": True, "value": "Walking the Coast Path", "checked": None},
                    {"identifier": "intro", "name": "Intro", "datatype": "ezxmltext", "required": True,
                     "value": "<p>Three days, <strong>64 kilometres</strong> and a lot of wind.</p>", "checked": None},
                    {"identifier": "publish_date", "name": "Publish date", "datatype": "ezdatetime", "required": False, "value": "1796115600", "checked": None},
                    {"identifier": "enable_comments", "name": "Enable comments", "datatype": "ezboolean", "required": False, "value": "1", "checked": True},
                    {"identifier": "tags", "name": "Tags", "datatype": "ezkeyword", "required": False, "value": "walking, coast, travel", "checked": None}]}}})
        fields = {f["identifier"]: f for f in v.get("fields", [])}
        if "title" in fields and len(fields["title"].get("value", "")) > 100:
            return err("BAD_USER_INPUT", 'Field "title": the text is longer than 100 characters.')
        if op == "CreateContent":
            status = "PUBLISHED" if v.get("publish") else "DRAFT"
            return self.send(200, {"data": {"createContent": {"status": status, "contentId": 170, "nodeId": 70, "version": 1}}})
        if op == "UpdateDraft":
            return err("DISABLED", "Draft editing is switched off (DraftEditing).")
        if op == "UpdateContent":
            status = "PUBLISHED" if v.get("publish") else "DRAFT"
            STATE["published"][v["id"]] = STATE["published"].get(v["id"], 1) + (1 if v.get("publish") else 0)
            return self.send(200, {"data": {"updateContent": {"status": status, "contentId": v["id"], "nodeId": 61, "version": 5}}})
        if op == "PublishDraft":
            if v.get("expectedVersion") and v["expectedVersion"] != 4:
                return err("CONFLICT", "A newer version was published.")
            return self.send(200, {"data": {"publishDraft": {"status": "PUBLISHED", "contentId": v["id"], "nodeId": 61, "version": v["version"]}}})
        if op == "DiscardDraft":
            return self.send(200, {"data": {"discardDraft": {"status": "DISCARDED"}}})
        if op == "UploadImage":
            if req.get("_files", 0) != 1:
                return err("BAD_USER_INPUT", "The multipart request has no file.")
            return self.send(200, {"data": {"uploadImage": {"status": "PUBLISHED", "contentId": 180, "nodeId": 80, "version": 1}}})
        return err("BAD_USER_INPUT", "Unknown operation %s" % op)


def main():
    global BASE
    server = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 0), Handler)
    BASE = "http://127.0.0.1:%d" % server.server_address[1]
    print(server.server_address[1], flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
