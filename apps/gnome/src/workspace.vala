// SPDX-License-Identifier: GPL-2.0-or-later
// The site the window works on: its client, session and capabilities (docs/spec.md, sections 2 and 15). The
// modes and screens shown follow what the site answers, never assumptions.

namespace Exp {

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

        /** The saver of drafts for the open site. */
        public DraftSaver saver () {
            return new DraftSaver (client, caps, store, Documents.get ("content.graphql"));
        }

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
            c.editorial = c.sets.contains ("editorial") || c.has_op ("editorial.capabilities");
            if (c.editorial && signed_in ()) {
                try {
                    c.read_editorial_capabilities (yield client.operation ("GET", "/editorial/capabilities"));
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
                yield sign_in.start (client, parent);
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
