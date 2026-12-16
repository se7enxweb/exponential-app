// SPDX-License-Identifier: GPL-2.0-or-later
// The site the window works on: its client, session and capabilities (docs/spec.md, sections 2 and 15). The
// modes and screens shown follow what the site answers, never assumptions.

namespace Exp {

    public class Capabilities : Object {
        public Exponential.Version? version = null;
        public GenericSet<string> sets = new GenericSet<string> (str_hash, str_equal);
        public GenericSet<string> operations = new GenericSet<string> (str_hash, str_equal);
        public bool graphql = false;
        public bool anonymous = true;
        public string? user_id = null;
        public string? user_name = null;
        public string? login = null;
        public string? siteaccess = null;
        public string[] languages = {};
        public int64 root_node_id = 2;
        public HashTable<string, string> access = new HashTable<string, string> (str_hash, str_equal);
        public GenericArray<string> notes = new GenericArray<string> ();

        public bool has_op (string id) {
            return operations.contains (id);
        }

        public bool allowed (string function) {
            var v = access.lookup (function);
            return v == "yes" || v == "limited";
        }

        public bool editor_available (bool signed_in) {
            if (!signed_in || !graphql || anonymous) return false;
            if (access.size () > 0) return allowed ("content/create") || allowed ("content/edit");
            return true;
        }

        public bool admin_available (bool signed_in) {
            if (!signed_in) return false;
            if (allowed ("setup/managecache") || allowed ("setup/system_info") || allowed ("user/read")) return true;
            foreach (var s in new string[] { "health.status", "notifications.list", "cache.status", "analytics.publishing", "editorial.inbox", "users.list" })
                if (has_op (s)) return true;
            return false;
        }

        /** Reads the answer of /operations: {"sets":[{"set":..}], "operations":[{"id":..}]}. */
        public void read_operations (Json.Node n) {
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var o = n.get_object ();
            if (o.has_member ("sets") && o.get_member ("sets").get_node_type () == Json.NodeType.ARRAY)
                o.get_array_member ("sets").foreach_element ((a, i, e) => {
                    if (e.get_node_type () == Json.NodeType.OBJECT && e.get_object ().has_member ("set")) sets.add (e.get_object ().get_string_member ("set"));
                });
            if (o.has_member ("operations") && o.get_member ("operations").get_node_type () == Json.NodeType.ARRAY)
                o.get_array_member ("operations").foreach_element ((a, i, e) => {
                    if (e.get_node_type () == Json.NodeType.OBJECT && e.get_object ().has_member ("id")) operations.add (e.get_object ().get_string_member ("id"));
                });
        }

        /** Reads access.check: {"functions":{"content/create":"yes",...}} or [{"function":..,"access":..}]. */
        public void read_access (Json.Node n) {
            Json.Node? list = n;
            if (n.get_node_type () == Json.NodeType.OBJECT) {
                var o = n.get_object ();
                foreach (var key in new string[] { "functions", "results", "items", "checks" })
                    if (o.has_member (key)) { list = o.get_member (key); break; }
            }
            if (list.get_node_type () == Json.NodeType.OBJECT) {
                list.get_object ().foreach_member ((o, k, v) => {
                    if (v.get_node_type () == Json.NodeType.VALUE) access.insert (k, v.get_string () ?? "");
                    else if (v.get_node_type () == Json.NodeType.OBJECT && v.get_object ().has_member ("access"))
                        access.insert (k, v.get_object ().get_string_member ("access"));
                });
            } else if (list.get_node_type () == Json.NodeType.ARRAY) {
                list.get_array ().foreach_element ((a, i, e) => {
                    if (e.get_node_type () != Json.NodeType.OBJECT) return;
                    var eo = e.get_object ();
                    var f = eo.has_member ("function") ? eo.get_string_member ("function")
                          : (eo.has_member ("module") && eo.has_member ("name") ? eo.get_string_member ("module") + "/" + eo.get_string_member ("name") : null);
                    var v = eo.has_member ("access") ? eo.get_string_member ("access") : (eo.has_member ("result") ? eo.get_string_member ("result") : null);
                    if (f != null && v != null) access.insert (f, v);
                });
            }
        }
    }

    public class Workspace : Object {
        public AppConfig config { get; construct; }
        public Store store { get; construct; }
        public Cache? cache { get; construct; }
        public SecretStore secrets { get; construct; }
        public Soup.Session http { get; construct; }
        public SignIn sign_in { get; construct; }

        public Site? site { get; private set; }
        public SiteClient? client { get; private set; }
        public Capabilities caps { get; private set; default = new Capabilities (); }
        public int unread { get; set; default = 0; }
        public bool discovering { get; private set; default = false; }

        public signal void site_changed ();
        public signal void capabilities_changed ();
        public signal void toast (string message);

        uint rediscover_id = 0;
        uint unread_id = 0;

        public Workspace (AppConfig config, Store store, Cache? cache, SecretStore secrets, Soup.Session http, SignIn sign_in) {
            Object (config: config, store: store, cache: cache, secrets: secrets, http: http, sign_in: sign_in);
            sign_in.completed.connect ((site_id, session) => on_signed_in.begin (site_id, session));
            sign_in.failed.connect ((site_id, message) => toast (message));
            // every 30 minutes (spec 15)
            rediscover_id = Timeout.add_seconds (1800, () => { discover.begin (); return Source.CONTINUE; });
            // the bell, every 5 minutes in the foreground (spec A3)
            unread_id = Timeout.add_seconds (300, () => { poll_unread.begin (); return Source.CONTINUE; });
        }

        public bool signed_in () {
            return client != null && client.session != null;
        }

        public string languages_header () {
            var langs = Intl.get_language_names ();
            var sb = new StringBuilder ();
            int q = 10;
            foreach (var l in langs) {
                if (l == "C" || l.contains (".") || l.contains ("@")) continue;
                if (sb.len > 0) sb.append (", ");
                sb.append (l.replace ("_", "-"));
                if (q < 10) sb.append (";q=0.%d".printf (q));
                q = int.max (1, q - 1);
            }
            return sb.str;
        }

        HashTable<string, Exponential.ContentClass> classes = new HashTable<string, Exponential.ContentClass> (str_hash, str_equal);
        bool classes_loaded = false;

        /** The content classes of the site (field order, names, datatypes, container). Cached per site. */
        public async Exponential.ContentClass? content_class (string identifier) {
            if (!classes_loaded) yield all_classes ();
            return classes.lookup (identifier);
        }

        public async GenericArray<Exponential.ContentClass> all_classes () {
            var list = new GenericArray<Exponential.ContentClass> ();
            if (client == null) return list;
            if (!classes_loaded) {
                Answer? a = client.cached ("/classes");
                try {
                    a = yield client.fetch ("/classes");
                } catch (Error e) {
                }
                if (a != null) {
                    var cl = Exponential.ContentClassList.from_json (a.node.get_object ());
                    if (cl.items != null) foreach (var c in cl.items.data) classes.insert (c.identifier, c);
                    classes_loaded = true;
                }
            }
            classes.foreach ((k, v) => list.add (v));
            list.sort ((a, b) => strcmp (a.name ?? a.identifier, b.name ?? b.identifier));
            return list;
        }

        public bool is_container (string? identifier) {
            if (identifier == null) return false;
            var c = classes.lookup (identifier);
            return c != null && c.container == true;
        }

        public async void open_site (string id) {
            classes.remove_all ();
            classes_loaded = false;
            var s = store.site (id);
            if (s == null) return;
            site = s;
            store.current_site = id;
            store.save ();
            client = new SiteClient (s, http, cache, secrets);
            client.accept_language = languages_header ();
            client.session_lost.connect (() => {
                toast (_("You were signed out of %s.").printf (s.name));
                discover.begin ();
            });
            sign_in.client_for_exchange = client;
            caps = new Capabilities ();
            client.session = yield secrets.load (s.id);
            site_changed ();
            yield discover ();
        }

        /** Capability discovery (spec 15): /version, /operations, the Session query, access.check. */
        public async void discover () {
            if (client == null) return;
            var c = new Capabilities ();
            discovering = true;
            var cv = client.cached ("/version");
            if (cv != null) c.version = Exponential.Version.from_json (cv.node.get_object ());
            try {
                var v = yield client.fetch ("/version");
                c.version = Exponential.Version.from_json (v.node.get_object ());
            } catch (Error e) {
                c.notes.add (e.message);
            }
            try {
                var ops = yield client.operation ("GET", "/operations");
                c.read_operations (ops);
            } catch (Error e) {
                // 404: no feature set is switched on
            }
            try {
                var doc = Documents.get ("session.graphql");
                var data = yield client.graphql (doc, "Session", null);
                c.graphql = true;
                if (data.has_member ("currentUser") && data.get_member ("currentUser").get_node_type () == Json.NodeType.OBJECT) {
                    var u = data.get_object_member ("currentUser");
                    c.anonymous = u.get_boolean_member_with_default ("anonymous", true);
                    var idn = u.get_member ("id");
                    c.user_id = idn == null || idn.is_null () ? null : (idn.get_value_type () == typeof (string) ? idn.get_string () : idn.get_int ().to_string ());
                    c.user_name = nonempty (u.get_string_member_with_default ("name", ""));
                    c.login = nonempty (u.get_string_member_with_default ("login", ""));
                }
                if (data.has_member ("siteaccess") && data.get_member ("siteaccess").get_node_type () == Json.NodeType.OBJECT) {
                    var sa = data.get_object_member ("siteaccess");
                    c.siteaccess = nonempty (sa.get_string_member_with_default ("name", ""));
                    c.root_node_id = sa.get_int_member_with_default ("rootNodeId", 2);
                    if (sa.has_member ("languages") && sa.get_member ("languages").get_node_type () == Json.NodeType.ARRAY) {
                        string[] l = {};
                        sa.get_array_member ("languages").foreach_element ((a, i, e) => l += e.get_string ());
                        c.languages = l;
                    }
                }
            } catch (Error e) {
                c.graphql = false;
            }
            if (signed_in () && (c.sets.contains ("access") || c.has_op ("access.check"))) {
                try {
                    var a = yield client.operation ("GET", "/access/check?functions=content/create,content/edit,setup/managecache,setup/system_info,user/read");
                    c.read_access (a);
                } catch (Error e) {
                }
            }
            if (client.session != null && c.user_id != null) {
                client.session.user_id = c.user_id;
                client.session.user_name = c.user_name;
                client.session.login = c.login;
            }
            caps = c;
            discovering = false;
            capabilities_changed ();
            yield poll_unread ();
        }

        static string? nonempty (string s) {
            return s != "" ? s : null;
        }

        public async void poll_unread () {
            if (client == null || !signed_in () || !caps.has_op ("notifications.unreadCount")) {
                unread = 0;
                return;
            }
            try {
                var n = yield client.operation ("GET", "/notifications/unread-count");
                if (n.get_node_type () == Json.NodeType.OBJECT) {
                    var o = n.get_object ();
                    foreach (var k in new string[] { "unread", "count", "unreadCount" })
                        if (o.has_member (k)) { unread = (int) o.get_int_member (k); break; }
                } else if (n.get_node_type () == Json.NodeType.VALUE) {
                    unread = (int) n.get_int ();
                }
            } catch (Error e) {
            }
        }

        public async void sign_in_start (Gtk.Window? parent) {
            if (site == null) return;
            try {
                yield sign_in.start (site, parent);
            } catch (Error e) {
                toast (_("The browser could not be opened: %s").printf (e.message));
            }
        }

        async void on_signed_in (string site_id, Session session) {
            if (client == null || client.site.id != site_id) return;
            client.session = session;
            yield secrets.save (session, client.site.name);
            yield discover ();
            toast (caps.user_name != null ? _("Signed in as %s.").printf (caps.user_name) : _("Signed in."));
        }

        /** Advanced: a personal API key (expk_...) instead of OAuth (spec 6). */
        public async bool use_api_key (string key) {
            if (client == null) return false;
            var s = new Session ();
            s.site_id = client.site.id;
            s.access_token = key.strip ();
            s.api_key = true;
            var previous = client.session;
            client.session = s;
            try {
                yield client.fetch ("/version");
            } catch (Error e) {
                client.session = previous;
                toast (e.message);
                return false;
            }
            yield secrets.save (s, client.site.name);
            yield discover ();
            if (caps.anonymous && caps.graphql) {
                toast (_("The site did not accept the key."));
                yield client.sign_out_locally ();
                return false;
            }
            return true;
        }

        public async void sign_out () {
            if (client == null) return;
            if (caps.has_op ("account.sessions.revoke")) {
                try {
                    var b = new Json.Builder ();
                    b.begin_object ().set_member_name ("current").add_boolean_value (true).end_object ();
                    yield client.operation ("POST", "/account/sessions/revoke", b.get_root ());
                } catch (Error e) {
                }
            }
            yield client.sign_out_locally ();
        }
    }

    /** The GraphQL documents of contract/graphql, built into the app. */
    namespace Documents {
        public string get (string name) {
            try {
                var b = resources_lookup_data (RESOURCE_PATH + "/graphql/" + name, ResourceLookupFlags.NONE);
                return (string) b.get_data ();
            } catch (Error e) {
                critical ("missing GraphQL document %s", name);
                return "";
            }
        }
    }
}
