#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later
"""A stand-in Exponential site for the tests: the core content API, the OAuth token end point, GraphQL (Session,
ContentVersion, the content mutations, UploadImage multipart) and a few feature-set operations. Answers follow the
kernel contract (docs: doc/eng-us/headless/*.md); nothing here talks to a real site.

Usage: python3 mock_site.py <port> [--draft-editing]   (prints "ready" when it listens)
"""
import base64
import hashlib
import json
import pathlib
import re
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FIXTURES = pathlib.Path(__file__).parent / "fixtures"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8766
DRAFT_EDITING = "--draft-editing" in sys.argv
BASE = f"http://127.0.0.1:{PORT}"

STATE = {
    "codes": {},          # code -> challenge
    "tokens": {"access-1": "refresh-1"},
    "published": {57: 3},  # content id -> published version
    "drafts": {},          # content id -> draft version
    "requests": [],
    "next_content": 1000,
}


def picture(path):
    """A soft two-colour gradient PNG, sized like the image alias in the path (stand-in photographs)."""
    import struct
    import zlib
    w, h = (240, 160) if "_small" in path else (960, 540)
    seed = int(hashlib.md5(path.encode()).hexdigest()[:6], 16)
    palette = [(241, 90, 40), (31, 95, 214), (14, 159, 143), (122, 42, 16), (64, 80, 120), (200, 150, 60)]
    a, b = palette[seed % len(palette)], palette[(seed // 7) % len(palette)]
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            t = (x / w * 0.6 + y / h * 0.4)
            rows.extend(int(a[i] * (1 - t) + b[i] * t) for i in range(3))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def fixture(name):
    text = (FIXTURES / name).read_text()
    return json.loads(text.replace("{BASE}", BASE))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def send_json(self, status, body, headers=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(status)
        if body is not None:
            self.send_header("Content-Type", "application/json")
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def problem(self, status, code, title="Problem"):
        self.send_json(status, {"type": "about:blank", "title": title, "status": status, "code": code,
                                "requestId": "req-test-1"}, {"X-Request-Id": "req-test-1"})

    def bearer(self):
        auth = self.headers.get("Authorization", "")
        return auth[7:] if auth.startswith("Bearer ") else None

    def with_etag(self, body, etag):
        if self.headers.get("If-None-Match") == etag:
            self.send_response(304)
            self.send_header("ETag", etag)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_json(200, body, {"ETag": etag, "X-Exponential-Schema": "da5fb4df49c5"})

    # ---- GET ------------------------------------------------------------------------------------------------
    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(url.query)
        path = url.path
        if path.startswith("/other/"):
            path = path[len("/other"):]  # a second site on the same server (site checks)
        STATE["requests"].append(("GET", self.path, self.headers.get("Authorization"), self.headers.get("X-Siteaccess"),
                                  self.headers.get("If-None-Match")))
        if path == "/__requests":
            return self.send_json(200, STATE["requests"])
        if path == "/__state":
            return self.send_json(200, {"last_redirect": STATE.get("last_redirect"), "uploads": STATE.get("uploads", {}),
                                        "published": {str(k): v for k, v in STATE["published"].items()}})
        if self.bearer() == "expired":
            return self.problem(401, "expired_token", "Expired")
        if path in ("/.well-known/oauth-authorization-server", "/api/auth/v1/oauth/metadata"):
            if STATE.get("no_metadata"):
                return self.problem(404, "not_found")
            return self.send_json(200, {"issuer": BASE, "authorization_endpoint": BASE + "/oauth/authorize",
                                        "token_endpoint": BASE + "/api/auth/v1/oauth/token",
                                        "response_types_supported": ["code"], "grant_types_supported": ["authorization_code", "refresh_token"],
                                        "code_challenge_methods_supported": ["S256"], "exp_refresh_token_rotation": True,
                                        "exp_refresh_token_reuse_detection": "public", "exp_loopback_redirect_any_port": True})
        if path == "/api/content/v1/version":
            return self.send_json(200, fixture("version.json"), {"X-Exponential-Schema": "da5fb4df49c5"})
        if path == "/api/content/v1/resolve":
            # Like a kernel before 6.0.15: path is required; urlAlias wins where it is known.
            if "path" not in q:
                return self.problem(400, "invalid_parameter", "path is required")
            alias = q.get("urlAlias", q["path"])[0]
            if alias in ("/", ""):
                return self.with_etag(fixture("root.json"), '"root-1"')
            return self.problem(404, "not_found", "Not found")
        if path == "/api/content/v1/locations/2":
            return self.with_etag(fixture("root.json"), '"root-1"')
        if path == "/api/content/v1/locations/2/children":
            page = fixture("children.json")
            offset = int(q.get("offset", ["0"])[0])
            limit = int(q.get("limit", ["25"])[0])
            items = page["items"][offset:offset + limit]
            page.update(items=items, offset=offset, limit=limit)
            return self.with_etag(page, '"children-%d-%d"' % (offset, limit))
        if path == "/api/content/v1/locations/60":
            return self.with_etag(fixture("article.json"), '"article-1"')
        if path == "/api/content/v1/content/57":
            return self.with_etag(fixture("article.json"), '"article-1"')
        if path == "/api/content/v1/classes":
            return self.with_etag(fixture("classes.json"), '"classes-1"')
        if path.startswith("/api/content/v1/classes/"):
            ident = path.rsplit("/", 1)[1]
            for c in fixture("classes.json")["items"]:
                if c["identifier"] == ident:
                    return self.send_json(200, c)
            return self.problem(404, "not_found")
        if path == "/api/content/v1/search":
            term = q.get("q", [""])[0].lower()
            items = [i for i in fixture("children.json")["items"] if term in i["name"].lower()]
            return self.send_json(200, {"items": items, "total": len(items), "limit": 25, "offset": 0, "nextCursor": None,
                                        "links": {"self": "", "next": None, "prev": None}})
        if path == "/api/content/v1/operations":
            sets = [{"set": "health", "version": "1", "operations": 3}, {"set": "operations", "version": "1", "operations": 2},
                    {"set": "editorial", "version": "1", "operations": 30}, {"set": "media", "version": "1", "operations": 8},
                    {"set": "notifications", "version": "1", "operations": 9}, {"set": "cache", "version": "1", "operations": 2},
                    {"set": "access", "version": "1", "operations": 2}]
            ops = [{"id": "health.status", "set": "health"}, {"id": "notifications.unreadCount", "set": "notifications"},
                   {"id": "cache.purge", "set": "cache"}, {"id": "access.check", "set": "access"}]
            return self.send_json(200, {"sets": sets, "operations": ops})
        if path == "/api/content/v1/access/check":
            if not self.bearer():
                return self.problem(401, "invalid_token")
            fns = q.get("functions", [""])[0].split(",")
            return self.send_json(200, {"items": [{"module": f.split("/")[0], "function": f.split("/")[1],
                                                   "access": "yes" if f != "user/read" else "no"} for f in fns]})
        if path == "/api/content/v1/editorial/capabilities":
            if not self.bearer():
                return self.problem(401, "unauthorized")
            return self.send_json(200, {"mutationsEnabled": True, "draftEditing": DRAFT_EDITING, "editLocks": False,
                                        "maxUploadSize": 10 * 1024 * 1024, "languages": ["eng-GB", "ger-DE"]})
        if path == "/api/content/v1/editorial/my-drafts":
            items = [{"objectId": cid, "version": v, "status": "draft", "creatorId": 14, "mine": True, "created": "2026-12-17T08:00:00+00:00",
                      "modified": "2026-12-17T09:00:00+00:00", "initialLanguage": "eng-GB", "languages": ["eng-GB"], "language": "eng-GB",
                      "name": STATE.get("names", {}).get(cid, f"Draft {cid}"), "classIdentifier": "article"}
                     for cid, v in STATE["drafts"].items() if v > STATE["published"].get(cid, 0)]
            return self.send_json(200, {"items": items, "total": len(items), "offset": 0, "limit": 25})
        m = re.match(r"^/api/content/v1/editorial/objects/(\d+)/versions$", path)
        if m:
            cid = int(m.group(1))
            pub = STATE["published"].get(cid, 0)
            items = [{"objectId": cid, "version": pub, "status": "published"}] if pub else []
            return self.send_json(200, {"items": items, "total": len(items), "offset": 0, "limit": 1})
        if path == "/api/content/v1/health/status":
            if not self.bearer():
                return self.problem(403, "forbidden")
            return self.send_json(200, {"status": "ok", "kernel": "6.0.15", "php": "8.5.13", "queue": {"workers": 2},
                                        "search": {"engine": "ezsearch"},
                                        "checks": [{"name": "database", "ok": True, "ms": 0.4}, {"name": "var", "ok": True, "ms": 0},
                                                   {"name": "cache", "ok": True, "ms": 0}, {"name": "storage", "ok": True, "ms": 0.2}]})
        if path == "/api/content/v1/cache/status":
            return self.send_json(200, {"http": {"enabled": True, "hits": 1824, "misses": 133, "stores": 140, "servers": 1},
                                        "responses": {"entries": 42, "bytes": 913408}})
        if path == "/api/content/v1/notifications/notifications":
            items = [{"id": 1, "type": "content.published", "title": "“Release notes 6.0.15” was published", "text": "By Erika Editor",
                      "created": "2026-12-16T09:12:00+00:00", "read": False, "url": BASE + "/item-61"},
                     {"id": 2, "type": "approval.waiting", "title": "An article waits for your approval", "text": "“Getting started”",
                      "created": "2026-12-15T16:40:00+00:00", "read": False},
                     {"id": 3, "type": "comment", "title": "New comment on “Headless API”", "text": "Great overview!",
                      "created": "2026-12-14T08:05:00+00:00", "read": True}]
            return self.send_json(200, {"items": items, "total": 3, "unread": 2})
        if path == "/api/content/v1/notifications/unread-count":
            return self.send_json(200, {"unread": 3})
        if path == "/api/content/v1/editorial/inbox":
            return self.problem(404, "DISABLED", "Switched off")
        if path.startswith("/var/storage/") and path.endswith(".png"):
            png = picture(path)
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Content-Length", str(len(png)))
            self.end_headers()
            self.wfile.write(png)
            return
        return self.problem(404, "not_found", "Not found")

    # ---- POST -----------------------------------------------------------------------------------------------
    def do_POST(self):
        url = urllib.parse.urlparse(self.path)
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length)
        STATE["requests"].append(("POST", self.path, self.headers.get("Authorization"), self.headers.get("X-Siteaccess")))
        if url.path == "/__code":
            # test helper: registers an authorization code with its PKCE challenge
            body = json.loads(raw)
            STATE["codes"][body["code"]] = body["challenge"]
            return self.send_json(200, {"ok": True})
        if url.path == "/api/auth/v1/oauth/token":
            form = {k: v[0] for k, v in urllib.parse.parse_qs(raw.decode()).items()}
            if form.get("grant_type") == "authorization_code":
                challenge = STATE["codes"].pop(form.get("code"), None)
                verifier = form.get("code_verifier", "")
                computed = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
                STATE["last_redirect"] = form.get("redirect_uri")
                if challenge is None or computed != challenge or not form.get("redirect_uri"):
                    return self.send_json(400, {"error": "invalid_grant", "error_description": "The code is not valid."})
                return self.send_json(200, {"access_token": "access-1", "refresh_token": "refresh-1", "expires_in": 3600})
            if form.get("grant_type") == "refresh_token":
                # rotation with reuse detection (kernel guide oauth-for-apps.md): every refresh token works once
                token = form.get("refresh_token")
                used = STATE.setdefault("used_refresh", set())
                if token in used:
                    return self.send_json(400, {"error": "invalid_grant",
                                                "error_description": "Specified refresh-token was already used; the sign-in was revoked."})
                if token and token.startswith("refresh-"):
                    used.add(token)
                    n = STATE.get("refresh_n", 1) + 1
                    STATE["refresh_n"] = n
                    return self.send_json(200, {"access_token": f"access-{n}", "refresh_token": f"refresh-{n}", "expires_in": 3600})
                return self.send_json(400, {"error": "invalid_grant"})
            return self.send_json(400, {"error": "unsupported_grant_type"})
        if url.path == "/api/graphql":
            return self.graphql(raw)
        m = re.match(r"^/api/content/v1/editorial/(content|objects/(\d+)/drafts|objects/(\d+)/versions/(\d+)/(publish|discard))$", url.path)
        if m:
            if not self.bearer():
                return self.problem(401, "unauthorized")
            body = json.loads(raw or b"{}")
            if m.group(1) == "content":
                title = next((f.get("value") for f in body.get("fields", []) if f.get("identifier") == "title"), None)
                if not title or title == "REJECT":
                    return self.send_json(400, {"type": "about:blank", "title": "Bad request", "status": 400, "code": "bad_request",
                                                "detail": "The title is required."})
                STATE["next_content"] += 1
                cid = STATE["next_content"]
                STATE["drafts"][cid] = 1
                STATE["published"][cid] = 0
                STATE.setdefault("names", {})[cid] = title
                return self.send_json(200, {"status": "draft", "contentId": cid, "nodeId": None, "version": 1})
            if m.group(2):
                cid = int(m.group(2))
                ver = max(STATE["published"].get(cid, 1), STATE["drafts"].get(cid, 0)) + 1
                STATE["drafts"][cid] = ver
                return self.send_json(200, {"objectId": cid, "version": ver, "status": "draft", "creatorId": 14, "mine": True,
                                            "created": "", "modified": "", "initialLanguage": "eng-GB", "languages": ["eng-GB"]})
            cid, ver, action = int(m.group(3)), int(m.group(4)), m.group(5)
            if action == "publish":
                STATE["published"][cid] = ver
                return self.send_json(200, {"objectId": cid, "version": ver, "publishAt": None, "takeDownAt": None,
                                            "deferred": False, "status": "published"})
            STATE["drafts"].pop(cid, None)
            return self.send_json(200, {"objectId": cid, "version": ver, "status": "discarded"})
        if url.path == "/api/content/v1/media/uploads":
            body = json.loads(raw)
            uid = f"up{len(STATE.setdefault('uploads', {})) + 1}"
            STATE["uploads"][uid] = {"meta": body, "bytes": 0, "state": "waiting"}
            return self.send_json(200, {"upload": {"uploadId": uid, "state": "waiting"}, "url": BASE + "/__upload/" + uid,
                                        "method": "PUT", "headers": {"Content-Type": body.get("type", "application/octet-stream")},
                                        "maxBytes": body["size"]})
        m = re.match(r"^/api/content/v1/media/uploads/(\w+)/commit$", url.path)
        if m:
            up = STATE.get("uploads", {}).get(m.group(1))
            if not up or up["bytes"] == 0:
                return self.problem(400, "bad_request", "Nothing uploaded")
            up["state"] = "committed"
            up["text"] = json.loads(raw or b"{}").get("text")
            return self.send_json(200, {"uploadId": m.group(1), "state": "committed"})
        if url.path == "/api/content/v1/cache/purge":
            body = json.loads(raw or b"{}")
            return self.send_json(200, {"purged": body.get("tags", []) or ["ez-all"], "dryRun": body.get("dryRun", False)})
        return self.problem(404, "not_found")

    def graphql(self, raw):
        ctype = self.headers.get("Content-Type", "")
        files = {}
        if ctype.startswith("multipart/form-data"):
            boundary = ctype.split("boundary=")[1].strip('"').encode()
            parts = {}
            for part in raw.split(b"--" + boundary):
                if b"\r\n\r\n" not in part:
                    continue
                head, body = part.split(b"\r\n\r\n", 1)
                m = re.search(rb'name="([^"]+)"', head)
                if m:
                    parts[m.group(1).decode()] = body[:-2] if body.endswith(b"\r\n") else body
            ops = json.loads(parts["operations"])
            mapping = json.loads(parts["map"])
            for key, targets in mapping.items():
                files[targets[0]] = len(parts.get(key, b""))
        else:
            ops = json.loads(raw)
        query = ops.get("query", "")
        v = ops.get("variables") or {}
        token = self.bearer()
        if token == "expired":
            return self.send_json(401, {"errors": [{"message": "expired", "extensions": {"code": "UNAUTHENTICATED"}}]})
        m = re.search(r"(query|mutation)\s+(\w+)", query)
        op = m.group(2) if m else ""
        if op == "Session":
            user = {"id": 14, "login": "editor", "name": "Erika Editor", "anonymous": False, "signedInBy": "token"} if token \
                else {"id": 10, "login": "anonymous", "name": "Anonymous", "anonymous": True, "signedInBy": None}
            return self.send_json(200, {"data": {"currentUser": user,
                                                 "siteaccess": {"name": "site", "languages": ["eng-GB", "ger-DE"],
                                                                "rootNodeId": 2, "schemaHash": "da5fb4df49c5"},
                                                 "translations": [{"code": "eng-GB", "name": "English"},
                                                                  {"code": "ger-DE", "name": "German"}]}})
        if not token and op != "ContentVersion":
            return self.send_json(200, {"errors": [{"message": "Sign in first", "extensions": {"code": "UNAUTHENTICATED"}}]})
        if op == "ContentVersion":
            return self.send_json(200, {"data": {"content": fixture("content_version.json")}})
        if op == "CreateContent":
            if not any(f.get("identifier") == "title" and f.get("value") and f.get("value") != "REJECT" for f in v.get("fields", [])):
                return self.send_json(200, {"errors": [{"message": "The title is required.",
                                                        "extensions": {"code": "BAD_USER_INPUT", "field": "title"}}]})
            STATE["next_content"] += 1
            cid = STATE["next_content"]
            STATE["drafts"][cid] = 1
            STATE["published"][cid] = 0
            return self.send_json(200, {"data": {"createContent": {"status": "DRAFT", "contentId": cid, "nodeId": None, "version": 1}}})
        if op == "UpdateDraft":
            if not DRAFT_EDITING:
                return self.send_json(200, {"errors": [{"message": 'Cannot query field "updateDraft" on type "Mutation".',
                                                        "extensions": {"code": "GRAPHQL_VALIDATION_FAILED"}}]})
            return self.send_json(200, {"data": {"updateDraft": {"status": "DRAFT", "contentId": v["id"], "nodeId": None,
                                                                 "version": v["version"]}}})
        if op == "UpdateContent":
            cid = v["id"]
            ver = max(STATE["published"].get(cid, 1), STATE["drafts"].get(cid, 0)) + 1
            STATE["drafts"][cid] = ver
            return self.send_json(200, {"data": {"updateContent": {"status": "DRAFT", "contentId": cid, "nodeId": None, "version": ver}}})
        if op == "PublishDraft":
            cid = v["id"]
            if v.get("expectedVersion") is not None and v["expectedVersion"] != STATE["published"].get(cid, 0):
                return self.send_json(200, {"errors": [{"message": "A newer version is published.",
                                                        "extensions": {"code": "CONFLICT"}}]})
            STATE["published"][cid] = v["version"]
            return self.send_json(200, {"data": {"publishDraft": {"status": "PUBLISHED", "contentId": cid, "nodeId": 60 if cid == 57 else 900,
                                                                  "version": v["version"]}}})
        if op == "DiscardDraft":
            return self.send_json(200, {"data": {"discardDraft": {"status": "DELETED"}}})
        if op == "UploadImage":
            if "variables.file" not in files:
                return self.send_json(200, {"errors": [{"message": "No file", "extensions": {"code": "BAD_USER_INPUT"}}]})
            return self.send_json(200, {"data": {"uploadImage": {"status": "PUBLISHED", "contentId": 777, "nodeId": 778, "version": 1}}})
        return self.send_json(200, {"errors": [{"message": f"Unknown operation {op}", "extensions": {"code": "GRAPHQL_VALIDATION_FAILED"}}]})

    def do_PUT(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length)
        m = re.match(r"^/__upload/(\w+)$", self.path)
        if m and m.group(1) in STATE.get("uploads", {}):
            if self.headers.get("Authorization"):
                return self.problem(400, "bad_request", "A signed upload takes no key")
            STATE["uploads"][m.group(1)]["bytes"] = len(raw)
            STATE["uploads"][m.group(1)]["contentType"] = self.headers.get("Content-Type")
            return self.send_json(200, {"ok": True})
        return self.problem(404, "not_found")

    def do_DELETE(self):
        STATE["requests"].append(("DELETE", self.path, self.headers.get("Authorization"), self.headers.get("X-Siteaccess")))
        return self.send_json(200, {"ok": True})


server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
print("ready", flush=True)
server.serve_forever()
