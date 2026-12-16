// SPDX-License-Identifier: GPL-2.0-or-later
// Routes and deep links (docs/spec.md, section 3.3). The same paths on every platform; on Linux they arrive as
// {urlScheme}:/<route> through the desktop file's scheme handler.

namespace Exp {

    public enum RouteKind {
        UNKNOWN, HOME, SITE, BROWSE, CONTENT, LOCATION, PATH, SEARCH, SAVED,
        DRAFTS, EDIT_NEW, EDIT, VERSIONS,
        ADMIN, ADMIN_APPROVALS, ADMIN_NOTIFICATIONS, ADMIN_USERS, ADMIN_CACHE, ADMIN_SYSTEM,
        SETTINGS, ABOUT, OAUTH_CALLBACK
    }

    public class Route : Object {
        public RouteKind kind = RouteKind.UNKNOWN;
        public int64 id = 0;
        public int64 version = 0;
        public string? text = null;
        public HashTable<string, string> query = new HashTable<string, string> (str_hash, str_equal);

        public string? param (string name) {
            return query.lookup (name);
        }

        /** A route from a path with query (/browse/2?x=1) or a URI of the app's scheme (scheme:/browse/2). */
        public static Route parse (string input, string? scheme = null) {
            var r = new Route ();
            var s = input.strip ();
            if (scheme != null && s.has_prefix (scheme + ":")) {
                s = s.substring (scheme.length + 1);
                // scheme://browse/2 (authority form) and scheme:/browse/2 are the same route
                if (s.has_prefix ("//")) s = s.substring (1);
            }
            var q = s.index_of_char ('?');
            if (q >= 0) {
                foreach (var pair in s.substring (q + 1).split ("&")) {
                    if (pair == "") continue;
                    var eq = pair.index_of_char ('=');
                    var k = Uri.unescape_string (eq >= 0 ? pair.substring (0, eq) : pair) ?? "";
                    var v = Uri.unescape_string ((eq >= 0 ? pair.substring (eq + 1) : "").replace ("+", " ")) ?? "";
                    r.query.insert (k, v);
                }
                s = s.substring (0, q);
            }
            var hash = s.index_of_char ('#');
            if (hash >= 0) s = s.substring (0, hash);
            if (!s.has_prefix ("/")) s = "/" + s;
            string[] parts = {};
            foreach (var p in s.split ("/")) if (p != "") parts += p;

            if (parts.length == 0) { r.kind = RouteKind.HOME; return r; }
            switch (parts[0]) {
            case "s":
                if (parts.length == 2) { r.kind = RouteKind.SITE; r.text = parts[1]; }
                break;
            case "browse":
                if (parts.length == 2 && number (parts[1], out r.id)) r.kind = RouteKind.BROWSE;
                break;
            case "content":
                if (parts.length == 2 && number (parts[1], out r.id)) r.kind = RouteKind.CONTENT;
                break;
            case "location":
                if (parts.length == 2 && number (parts[1], out r.id)) r.kind = RouteKind.LOCATION;
                break;
            case "path":
                if (parts.length >= 2) {
                    r.kind = RouteKind.PATH;
                    var sb = new StringBuilder ();
                    for (int i = 1; i < parts.length; i++) sb.append ("/").append (Uri.unescape_string (parts[i]) ?? parts[i]);
                    r.text = sb.str;
                }
                break;
            case "search":
                if (parts.length == 1) { r.kind = RouteKind.SEARCH; r.text = r.param ("q") ?? ""; }
                break;
            case "saved":
                if (parts.length == 1) r.kind = RouteKind.SAVED;
                break;
            case "settings":
                if (parts.length == 1) r.kind = RouteKind.SETTINGS;
                break;
            case "about":
                if (parts.length == 1) r.kind = RouteKind.ABOUT;
                break;
            case "oauth":
                if (parts.length == 2 && parts[1] == "callback") r.kind = RouteKind.OAUTH_CALLBACK;
                break;
            case "edit":
                if (parts.length == 2 && parts[1] == "drafts") r.kind = RouteKind.DRAFTS;
                else if (parts.length == 2 && parts[1] == "new") {
                    r.kind = RouteKind.EDIT_NEW;
                    number (r.param ("parent") ?? "", out r.id);
                    r.text = r.param ("class");
                } else if (parts.length == 3 && number (parts[1], out r.id)) {
                    if (parts[2] == "versions") r.kind = RouteKind.VERSIONS;
                    else if (number (parts[2], out r.version)) { r.kind = RouteKind.EDIT; r.text = r.param ("language"); }
                }
                break;
            case "admin":
                if (parts.length == 1) r.kind = RouteKind.ADMIN;
                else if (parts.length == 2) {
                    switch (parts[1]) {
                    case "approvals": r.kind = RouteKind.ADMIN_APPROVALS; break;
                    case "notifications": r.kind = RouteKind.ADMIN_NOTIFICATIONS; break;
                    case "users": r.kind = RouteKind.ADMIN_USERS; break;
                    case "cache": r.kind = RouteKind.ADMIN_CACHE; break;
                    case "system": r.kind = RouteKind.ADMIN_SYSTEM; break;
                    default: break;
                    }
                }
                break;
            default:
                break;
            }
            return r;
        }

        static bool number (string s, out int64 v) {
            v = 0;
            if (s == "" || s.length > 18) return false;
            for (int i = 0; i < s.length; i++) if (!s[i].isdigit ()) return false;
            v = int64.parse (s);
            return v > 0;
        }
    }
}
