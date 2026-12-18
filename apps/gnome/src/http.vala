// SPDX-License-Identifier: GPL-2.0-or-later
// The transport of one site: the core REST contract with ETag caching (stale-while-revalidate is done by the
// pages: cached() first, then fetch()), GraphQL for writes, feature-set operations, and the token refresh of
// spec 6. The JSON answers are read into the models of exponentialcms-client-vala (Exponential.*).

namespace Exp {

    public class Answer : Object {
        public Json.Node node;
        public bool from_cache;
        public int64 fetched_at;
        public bool stale;
    }

    public class SiteClient : Object {
        /** The /resolve request for a URL alias. urlAlias is the parameter since 6.0.15; path goes along too,
         * because older kernels require it, and the contract lets urlAlias win when both are sent. */
        public static string resolve_path (string url_alias, string? lang_query = null) {
            var a = Uri.escape_string (url_alias, null, false);
            return "/resolve?urlAlias=" + a + "&path=" + a + (lang_query != null && lang_query != "" ? "&" + lang_query : "");
        }

        public Site site { get; construct; }
        public Soup.Session http { get; construct; }
        public Cache? cache { get; construct; }
        public SecretStore? secrets { get; construct; }
        public Session? session { get; set; }
        public bool offline { get; set; default = false; }
        public string? last_request_id = null;
        public string? served_schema_hash = null;
        /** The text the site answers with: its preferred languages (Accept-Language). */
        public string? accept_language = null;

        public signal void session_lost ();

        public SiteClient (Site site, Soup.Session http, Cache? cache, SecretStore? secrets) {
            Object (site: site, http: http, cache: cache, secrets: secrets);
        }

        public string base_url () {
            var u = site.base_url;
            while (u.has_suffix ("/")) u = u.substring (0, u.length - 1);
            return u;
        }

        public string api () {
            return base_url () + "/api/content/v1";
        }

        public string? user_key () {
            if (session == null) return null;
            return session.user_id ?? session.login ?? "signed-in";
        }

        // ---------- the low level request ----------

        async Bytes send (Soup.Message msg, bool auth, Cancellable? cancellable) throws Error {
            msg.request_headers.replace ("Accept", "application/json");
            if (site.siteaccess != null && site.siteaccess != "") msg.request_headers.replace ("X-Siteaccess", site.siteaccess);
            if (accept_language != null) msg.request_headers.replace ("Accept-Language", accept_language);
            if (auth && session != null) {
                if (session.expiring ()) yield refresh ();
                if (session != null) msg.request_headers.replace ("Authorization", "Bearer " + session.access_token);
            }
            Bytes bytes;
            try {
                bytes = yield http.send_and_read_async (msg, Priority.DEFAULT, cancellable);
            } catch (Error e) {
                if (e is IOError.CANCELLED) throw e;
                offline = true;
                throw Failure.from_http (0, null, null, null).to_error ();
            }
            offline = false;
            last_request_id = msg.response_headers.get_one ("X-Request-Id");
            var hash = msg.response_headers.get_one ("X-Exponential-Schema");
            if (hash != null) served_schema_hash = hash;
            return bytes;
        }

        static string text_of (Bytes b) {
            if (b.get_size () == 0) return "";
            return (string) b.get_data ();
        }

        Error failure (Soup.Message msg, Bytes body) {
            return Failure.from_http (msg.status_code, text_of (body), msg.response_headers.get_one ("X-Request-Id"),
                                      msg.response_headers.get_one ("Retry-After")).to_error ();
        }

        static Json.Node parse (Bytes b) throws Error {
            var p = new Json.Parser ();
            p.load_from_data (text_of (b), (ssize_t) b.get_size ());
            var root = p.get_root ();
            if (root == null) throw Failure.from_http (502, null, null, null).to_error ();
            return root.copy ();
        }

        class Response {
            public uint status;
            public Soup.MessageHeaders headers;
            public Bytes bytes;
        }

        /** A request with one retry after a refresh when the token was refused (spec 6, step 5). */
        async Response request (string method, string url, Bytes? body, string? content_type,
                                Cancellable? cancellable = null, string? etag = null) throws Error {
            for (int attempt = 0; ; attempt++) {
                var msg = new Soup.Message (method, url);
                if (msg == null) throw new IOError.INVALID_ARGUMENT ("invalid address %s", url);
                if (body != null) msg.set_request_body_from_bytes (content_type, body);
                if (etag != null) msg.request_headers.replace ("If-None-Match", etag);
                var sent_token = session != null ? session.access_token : null;
                var bytes = yield send (msg, true, cancellable);
                if (msg.status_code == 401 && attempt == 0 && session != null && !session.api_key && session.refresh_token != "") {
                    // another request may have refreshed meanwhile: then the retry uses its token (one refresh per site)
                    if (session.access_token == sent_token) {
                        try {
                            yield refresh ();
                        } catch (Error e) {
                        }
                    }
                    if (session != null) continue;
                }
                if (msg.status_code == 304 || (msg.status_code >= 200 && msg.status_code < 300)) {
                    var r = new Response ();
                    r.status = msg.status_code;
                    r.headers = msg.response_headers;
                    r.bytes = bytes;
                    return r;
                }
                throw failure (msg, bytes);
            }
        }

        // ---------- the core REST contract ----------

        /** The cached answer of a GET, or null (the first half of stale-while-revalidate). */
        public Answer? cached (string path_query) {
            if (cache == null) return null;
            try {
                var e = cache.get (Cache.key (site.id, "GET", path_query, user_key ()));
                if (e == null && session != null) e = cache.get (Cache.key (site.id, "GET", path_query, null));
                if (e == null) return null;
                var p = new Json.Parser ();
                p.load_from_data (e.body);
                var a = new Answer ();
                a.node = p.get_root ().copy ();
                a.from_cache = true;
                a.fetched_at = e.fetched_at;
                a.stale = e.age () > 300;
                return a;
            } catch (Error e) {
                return null;
            }
        }

        /** GET with If-None-Match; offline it answers from the cache when it can. */
        public async Answer fetch (string path_query, Cancellable? cancellable = null) throws Error {
            var key = Cache.key (site.id, "GET", path_query, user_key ());
            CacheEntry? entry = null;
            if (cache != null) {
                try { entry = cache.get (key); } catch (Error e) { }
            }
            Response resp;
            try {
                resp = yield request ("GET", api () + path_query, null, null, cancellable, entry != null ? entry.etag : null);
            } catch (Error e) {
                if (Failures.kind_of (e) == FailureKind.NETWORK) {
                    var c = cached (path_query);
                    if (c != null) return c;
                }
                throw e;
            }
            var status = resp.status;
            var headers = resp.headers;
            var bytes = resp.bytes;
            var a = new Answer ();
            a.fetched_at = get_real_time () / 1000000;
            if (status == 304 && entry != null) {
                try { cache.revalidated (key); } catch (Error e) { }
                var p = new Json.Parser ();
                p.load_from_data (entry.body);
                a.node = p.get_root ().copy ();
                return a;
            }
            a.node = parse (bytes);
            if (cache != null) {
                try {
                    string? name, text;
                    describe (a.node, out name, out text);
                    cache.put (key, site.id, user_key (), text_of (bytes), headers.get_one ("ETag"), name, text);
                    index_items (a.node);
                } catch (Error e) {
                    warning ("cache: %s", e.message);
                }
            }
            return a;
        }

        /** The name and plain text of a content answer, for the local search. */
        static void describe (Json.Node n, out string? name, out string? text) {
            name = null;
            text = null;
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var o = n.get_object ();
            if (!o.has_member ("classIdentifier") || !o.has_member ("name")) return;
            name = o.get_string_member ("name");
            var sb = new StringBuilder ();
            if (o.has_member ("fields") && o.get_member ("fields").get_node_type () == Json.NodeType.OBJECT) {
                o.get_object_member ("fields").foreach_member ((fo, k, v) => {
                    if (v.get_node_type () == Json.NodeType.VALUE && v.get_value_type () == typeof (string)) sb.append (v.get_string ()).append (" ");
                    else if (v.get_node_type () == Json.NodeType.OBJECT && v.get_object ().has_member ("text")) {
                        var t = v.get_object ().get_member ("text");
                        if (!t.is_null ()) sb.append (t.get_string ()).append (" ");
                    }
                });
            }
            text = sb.str.length > 20000 ? sb.str.substring (0, 20000) : sb.str;
        }

        /** The items of a page are searchable offline too. */
        void index_items (Json.Node n) throws Error {
            if (n.get_node_type () != Json.NodeType.OBJECT || !n.get_object ().has_member ("items")) return;
            var items = n.get_object ().get_member ("items");
            if (items.get_node_type () != Json.NodeType.ARRAY) return;
            foreach (var item in items.get_array ().get_elements ()) {
                string? name, text;
                describe (item, out name, out text);
                if (name == null) continue;
                var id = item.get_object ().get_int_member_with_default ("id", 0);
                var g = new Json.Generator ();
                g.set_root (item);
                cache.put ("item %s %lld %s".printf (site.id, id, user_key () ?? "anon"), site.id, user_key (), g.to_data (null), null, name, text);
            }
        }

        // Typed reads through the generated models.
        public static Exponential.ContentBase content (Json.Node n) {
            return Exponential.ContentBase.from_json (n.get_object ());
        }

        public static Exponential.ContentPage page (Json.Node n) {
            return Exponential.ContentPage.from_json (n.get_object ());
        }

        // ---------- GraphQL ----------

        public async Json.Object graphql (string document, string? operation, Json.Object? variables,
                                          Cancellable? cancellable = null) throws Error {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("query").add_string_value (document);
            if (operation != null) b.set_member_name ("operationName").add_string_value (operation);
            if (variables != null) {
                var vn = new Json.Node (Json.NodeType.OBJECT);
                vn.set_object (variables);
                b.set_member_name ("variables").add_value (vn);
            }
            b.end_object ();
            var g = new Json.Generator ();
            g.set_root (b.get_root ());
            var body = new Bytes (g.to_data (null).data);
            var resp = yield request ("POST", base_url () + "/api/graphql", body, "application/json", cancellable);
            return graphql_result (resp.bytes);
        }

        Json.Object graphql_result (Bytes bytes) throws Error {
            var root = parse (bytes);
            if (root.get_node_type () != Json.NodeType.OBJECT) throw Failure.from_http (502, null, last_request_id, null).to_error ();
            var o = root.get_object ();
            if (o.has_member ("errors") && o.get_member ("errors").get_node_type () == Json.NodeType.ARRAY && o.get_array_member ("errors").get_length () > 0) {
                var f = Failure.from_graphql (o.get_array_member ("errors"), last_request_id);
                last_failure = f;
                throw f.to_error ();
            }
            if (!o.has_member ("data") || o.get_member ("data").get_node_type () != Json.NodeType.OBJECT)
                throw Failure.from_http (502, null, last_request_id, null).to_error ();
            return o.get_object_member ("data");
        }

        /** The failure of the last GraphQL answer with errors (for the field a BAD_USER_INPUT names). */
        public Failure? last_failure = null;

        /**
         * A GraphQL multipart request (graphql-multipart-request-spec): operations, map {"0":[path], ...}, the files
         * in the parts "0", "1" ... progress gets 0..1 while the body is written.
         */
        public async Json.Object graphql_upload (string document, string operation, Json.Object variables,
                                                 string[] paths, File[] files, string[] mimes,
                                                 owned ProgressFunc? progress, Cancellable? cancellable = null) throws Error {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("query").add_string_value (document);
            b.set_member_name ("operationName").add_string_value (operation);
            var vn = new Json.Node (Json.NodeType.OBJECT);
            vn.set_object (variables);
            b.set_member_name ("variables").add_value (vn);
            b.end_object ();
            var g = new Json.Generator ();
            g.set_root (b.get_root ());
            var mp = new Soup.Multipart ("multipart/form-data");
            mp.append_form_string ("operations", g.to_data (null));
            var map = new StringBuilder ("{");
            for (int i = 0; i < paths.length; i++) {
                if (i > 0) map.append (",");
                map.append ("\"%d\":[\"%s\"]".printf (i, paths[i]));
            }
            map.append ("}");
            mp.append_form_string ("map", map.str);
            for (int i = 0; i < files.length; i++) {
                var contents = yield files[i].load_bytes_async (cancellable, null);
                mp.append_form_file (i.to_string (), files[i].get_basename (), mimes[i], contents);
            }
            for (int attempt = 0; ; attempt++) {
                var msg = new Soup.Message.from_multipart (base_url () + "/api/graphql", mp);
                int64 total = msg.request_headers.get_content_length ();
                int64 sent = 0;
                if (progress != null) {
                    msg.wrote_body_data.connect ((chunk) => {
                        sent += chunk;
                        if (total > 0) progress ((double) sent / total);
                    });
                }
                var bytes = yield send (msg, true, cancellable);
                if (msg.status_code == 401 && attempt == 0 && session != null && session.refresh_token != "") {
                    try { yield refresh (); } catch (Error e) { }
                    if (session != null) continue;
                }
                if (msg.status_code < 200 || msg.status_code >= 300) throw failure (msg, bytes);
                if (progress != null) progress (1.0);
                return graphql_result (bytes);
            }
        }

        public delegate void ProgressFunc (double fraction);

        // ---------- feature sets ----------

        /** An operation of a feature set: GET or POST below /api/content/v1/. */
        public async Json.Node operation (string method, string path, Json.Node? input = null,
                                          Cancellable? cancellable = null) throws Error {
            Bytes? body = null;
            if (input != null) {
                var g = new Json.Generator ();
                g.set_root (input);
                body = new Bytes (g.to_data (null).data);
            } else if (method == "POST") {
                body = new Bytes ("{}".data);
            }
            var resp = yield request (method, api () + path, body, "application/json", cancellable);
            if (resp.bytes.get_size () == 0) return new Json.Node (Json.NodeType.NULL);
            return parse (resp.bytes);
        }

        // ---------- media uploads into a draft (set media) ----------

        /**
         * A file for an image, file or media field of a draft: sign (POST /media/uploads), send the bytes to the
         * address the site gives with its headers (PUT), commit with the alternative text or file name
         * (POST /media/uploads/{id}/commit). Refused before sending when it is larger than max_bytes (0: no limit).
         */
        public async Json.Object upload_to_draft (int64 content_id, int64 version, string attribute, string? language,
                                                  File file, string mime, string? text, int64 max_bytes = 0,
                                                  Cancellable? cancellable = null) throws Error {
            var info = yield file.query_info_async ("standard::size", FileQueryInfoFlags.NONE, Priority.DEFAULT, cancellable);
            var size = info.get_size ();
            if (max_bytes > 0 && size > max_bytes) throw too_large (size, max_bytes);
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("contentId").add_int_value (content_id);
            b.set_member_name ("version").add_int_value (version);
            b.set_member_name ("attribute").add_string_value (attribute);
            b.set_member_name ("name").add_string_value (file.get_basename ());
            b.set_member_name ("size").add_int_value (size);
            b.set_member_name ("type").add_string_value (mime);
            if (language != null && language != "") b.set_member_name ("language").add_string_value (language);
            b.end_object ();
            var signed = (yield operation ("POST", "/media/uploads", b.get_root (), cancellable)).get_object ();
            var upload = signed.get_object_member ("upload");
            var id = upload.get_string_member ("uploadId");
            var limit = signed.get_int_member_with_default ("maxBytes", 0);
            if (limit > 0 && size > limit) throw too_large (size, limit);
            var url = signed.get_string_member ("url");
            if (url.has_prefix ("/")) url = base_url () + url;
            var msg = new Soup.Message (signed.get_string_member_with_default ("method", "PUT"), url);
            if (msg == null) throw new IOError.INVALID_ARGUMENT ("invalid upload address");
            var contents = yield file.load_bytes_async (cancellable, null);
            msg.set_request_body_from_bytes (mime, contents);
            if (signed.has_member ("headers") && signed.get_member ("headers").get_node_type () == Json.NodeType.OBJECT)
                signed.get_object_member ("headers").foreach_member ((o, k, v) => msg.request_headers.replace (k, v.get_string ()));
            // no key on the PUT: the signature in the address is the permission (doc/eng-us/headless/media.md)
            var put = yield send (msg, false, cancellable);
            if (msg.status_code < 200 || msg.status_code >= 300) throw failure (msg, put);
            var c = new Json.Builder ();
            c.begin_object ();
            if (text != null) c.set_member_name ("text").add_string_value (text);
            c.end_object ();
            return (yield operation ("POST", "/media/uploads/%s/commit".printf (Uri.escape_string (id, null, false)), c.get_root (), cancellable)).get_object ();
        }

        static Error too_large (int64 size, int64 limit) {
            var f = new Failure ();
            f.kind = FailureKind.BAD_INPUT;
            f.detail = _("The file is too large (%s); the site takes at most %s.").printf (format_size ((uint64) size), format_size ((uint64) limit));
            return f.to_error ();
        }

        // ---------- OAuth ----------

        /** The OAuth end points of the site (RFC 8414 metadata, or the defaults of Exponential 6.0.15). */
        public OAuthMetadata metadata { get; set; default = new OAuthMetadata (); }
        bool metadata_loaded = false;

        public string token_endpoint () {
            return metadata.token_endpoint ?? base_url () + "/api/auth/v1/oauth/token";
        }

        public string authorization_endpoint () {
            return metadata.authorization_endpoint ?? base_url () + "/oauth/authorize";
        }

        /**
         * Discovery: /.well-known/oauth-authorization-server, then /api/auth/v1/oauth/metadata (for web servers that
         * do not pass /.well-known to the installation), then the defaults. Read once per client.
         */
        public async OAuthMetadata discover_oauth (Cancellable? cancellable = null) {
            if (metadata_loaded) return metadata;
            foreach (var path in new string[] { "/.well-known/oauth-authorization-server", "/api/auth/v1/oauth/metadata" }) {
                try {
                    var msg = new Soup.Message ("GET", base_url () + path);
                    var bytes = yield send (msg, false, cancellable);
                    if (msg.status_code != 200) continue;
                    var m = OAuthMetadata.parse (parse (bytes));
                    if (m != null) {
                        metadata = m;
                        break;
                    }
                } catch (Error e) {
                    if (e is IOError.CANCELLED) break;
                }
            }
            metadata_loaded = true;
            return metadata;
        }

        /** The authorize address for a sign-in with PKCE S256. */
        public string authorize_url (string redirect_uri, string state, string challenge) {
            var ep = authorization_endpoint ();
            // scope is always sent, empty when the app asks for none: kernels with the consent loop bug keep showing
            // the consent page for an authorize request without a scope parameter instead of answering with the code.
            return "%s%sresponse_type=code&client_id=%s&redirect_uri=%s&state=%s&code_challenge=%s&code_challenge_method=S256&scope=".printf (
                ep, ep.contains ("?") ? "&" : "?", Uri.escape_string (site.client_id, null, false),
                Uri.escape_string (redirect_uri, null, false), Uri.escape_string (state, null, false), challenge);
        }

        /** Token endpoint answer into a session. */
        public static Session session_from_token (string site_id, Json.Object o) throws Error {
            if (!o.has_member ("access_token")) throw Failure.from_http (502, null, null, null).to_error ();
            var s = new Session ();
            s.site_id = site_id;
            s.access_token = o.get_string_member ("access_token");
            s.refresh_token = o.has_member ("refresh_token") && !o.get_member ("refresh_token").is_null () ? o.get_string_member ("refresh_token") : "";
            var expires = o.has_member ("expires_in") ? o.get_member ("expires_in") : null;
            int64 secs = 3600;
            if (expires != null && expires.get_value_type () == typeof (int64)) secs = expires.get_int ();
            else if (expires != null && expires.get_value_type () == typeof (string)) secs = int64.parse (expires.get_string ());
            s.expires_at = get_real_time () / 1000000 + secs;
            return s;
        }

        public async Session token_request (HashTable<string, string> form) throws Error {
            var msg = new Soup.Message.from_encoded_form ("POST", token_endpoint (), Soup.Form.encode_hash (form));
            var bytes = yield send (msg, false, null);
            if (msg.status_code < 200 || msg.status_code >= 300) throw failure (msg, bytes);
            return session_from_token (site.id, parse (bytes).get_object ());
        }

        bool refreshing = false;

        /** Refresh 60 s before expiry or after a 401; a failed refresh signs the site out (spec 6). */
        public async void refresh () throws Error {
            if (session == null || session.api_key) return;
            if (refreshing) {
                while (refreshing) {
                    Timeout.add (50, refresh.callback);
                    yield;
                }
                return;
            }
            refreshing = true;
            try {
                var form = new HashTable<string, string> (str_hash, str_equal);
                form.insert ("grant_type", "refresh_token");
                form.insert ("refresh_token", session.refresh_token);
                form.insert ("client_id", site.client_id);
                var old = session;
                var fresh = yield token_request (form);
                fresh.user_id = old.user_id; fresh.user_name = old.user_name; fresh.login = old.login;
                // rotation: every refresh returns a new refresh token and uses up the old one; only the newest is
                // kept. A server that does not rotate sends none, and the old one stays good.
                if (fresh.refresh_token == "") fresh.refresh_token = old.refresh_token;
                session = fresh;
                if (secrets != null) yield secrets.save (fresh, site.name);
            } catch (Error e) {
                // invalid_grant (a used-up token came back: the server revoked the sign-in) or another refusal
                // signs the site out; a network or server failure keeps the session for the next attempt
                var k = Failures.kind_of (e);
                if (k == FailureKind.BAD_INPUT || k == FailureKind.UNAUTHORIZED || k == FailureKind.FORBIDDEN) {
                    yield sign_out_locally ();
                }
                refreshing = false;
                throw e;
            }
            refreshing = false;
        }

        /** Deletes the tokens and the private cache of the site (spec 6 sign-out, spec 8). */
        public async void sign_out_locally () {
            session = null;
            if (secrets != null) yield secrets.forget (site.id);
            if (cache != null) {
                try { cache.forget_private (site.id); } catch (Error e) { }
            }
            session_lost ();
        }

        // ---------- site check (spec 7) ----------

        /** GET {url}/api/content/v1/version with the distinct failures of spec 7. */
        public static async Exponential.Version check_site (Soup.Session http, string url, Cancellable? cancellable = null) throws Error {
            var u = url.strip ();
            while (u.has_suffix ("/")) u = u.substring (0, u.length - 1);
            var msg = new Soup.Message ("GET", u + "/api/content/v1/version");
            if (msg == null) throw new IOError.INVALID_ARGUMENT (_("This is not a web address."));
            msg.request_headers.replace ("Accept", "application/json");
            Bytes bytes;
            try {
                bytes = yield http.send_and_read_async (msg, Priority.DEFAULT, cancellable);
            } catch (Error e) {
                if (e is IOError.CANCELLED) throw e;
                throw Failure.from_http (0, null, null, null).to_error ();
            }
            var text = text_of (bytes);
            if (msg.status_code == 404) {
                var f = Failure.from_http (404, text, null, null);
                if (f.kind == FailureKind.DISABLED) throw f.to_error ();
                // a 404 without the problem of the API: an Exponential older than the content API, or another site
                var tf = new Failure ();
                tf.kind = text.contains ("\"code\"") ? FailureKind.TOO_OLD : FailureKind.NOT_EXPONENTIAL;
                throw tf.to_error ();
            }
            if (msg.status_code < 200 || msg.status_code >= 300) throw failure_static (msg, bytes);
            try {
                var p = new Json.Parser ();
                p.load_from_data (text, (ssize_t) bytes.get_size ());
                var o = p.get_root ().get_object ();
                if (o == null || !o.has_member ("api")) throw new IOError.INVALID_DATA ("no api");
                return Exponential.Version.from_json (o);
            } catch (Error e) {
                var nf = new Failure ();
                nf.kind = FailureKind.NOT_EXPONENTIAL;
                throw nf.to_error ();
            }
        }

        static Error failure_static (Soup.Message msg, Bytes body) {
            return Failure.from_http (msg.status_code, text_of (body), msg.response_headers.get_one ("X-Request-Id"),
                                      msg.response_headers.get_one ("Retry-After")).to_error ();
        }
    }
}

namespace Exp {
    /** RFC 8414 authorization server metadata, with the Exponential extensions the app uses. */
    public class OAuthMetadata : Object {
        public string? issuer = null;
        public string? authorization_endpoint = null;
        public string? token_endpoint = null;
        /** exp_loopback_redirect_any_port: a loopback redirect may use any port (RFC 8252 section 7.3). */
        public bool loopback_any_port = false;
        public bool refresh_token_rotation = false;
        public bool from_server = false;

        public static OAuthMetadata? parse (Json.Node n) {
            if (n.get_node_type () != Json.NodeType.OBJECT) return null;
            var o = n.get_object ();
            var m = new OAuthMetadata ();
            m.issuer = o.has_member ("issuer") ? o.get_string_member_with_default ("issuer", "") : null;
            var a = o.get_string_member_with_default ("authorization_endpoint", "");
            var t = o.get_string_member_with_default ("token_endpoint", "");
            // only https end points, or http on a loopback address (development); anything else is ignored
            if (safe (a)) m.authorization_endpoint = a;
            if (safe (t)) m.token_endpoint = t;
            if (m.authorization_endpoint == null && m.token_endpoint == null) return null;
            m.loopback_any_port = o.get_boolean_member_with_default ("exp_loopback_redirect_any_port", false);
            m.refresh_token_rotation = o.get_boolean_member_with_default ("exp_refresh_token_rotation", false);
            m.from_server = true;
            return m;
        }

        static bool safe (string u) {
            return u.has_prefix ("https://") || u.has_prefix ("http://127.0.0.1") || u.has_prefix ("http://[::1]");
        }
    }
}
