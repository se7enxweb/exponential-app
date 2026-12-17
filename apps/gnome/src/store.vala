// SPDX-License-Identifier: GPL-2.0-or-later
// What the app keeps on disk besides the cache: the sites the user added, bookmarks, the drafts index, recent
// searches, the last mode per site and the preferences. One JSON file in the user data directory (spec 5.3 names).

namespace Exp {

    public class Site : Object {
        public string id { get; set; }
        public string name { get; set; }
        public string base_url { get; set; }
        public string? siteaccess { get; set; }
        public string client_id { get; set; default = "exponential-app"; }
        public string? redirect_uri { get; set; }
        /** From the white-label configuration (cannot be removed when the list is locked). */
        public bool builtin { get; set; }

        public string host () {
            var u = base_url;
            try {
                var uri = Uri.parse (u, UriFlags.NONE);
                return uri.get_host () ?? u;
            } catch (Error e) {
                return u;
            }
        }
    }

    public class Bookmark : Object {
        public string site_id;
        public int64 content_id;
        public int64 location_id;
        public string name;
        public string? class_identifier;
        public int64 added_at;
    }

    public class DraftRef : Object {
        public string site_id;
        public int64 content_id;     // 0 while the draft exists only on this device
        public int64 version;
        public int64 parent_location_id;
        public string language;
        public string class_identifier;
        public string name;
        public int64 modified;
        public bool local_only;
        /** A save waits for a connection (spec 8). */
        public bool pending_save;
        /** The form as the user left it: identifier -> value (autosave, spec E3). */
        public Json.Object? form;
        public string local_id;
    }

    public class Store : Object {
        public string path;
        public GenericArray<Site> sites = new GenericArray<Site> ();
        public GenericArray<Bookmark> bookmarks = new GenericArray<Bookmark> ();
        public GenericArray<DraftRef> drafts = new GenericArray<DraftRef> ();
        public HashTable<string, string> last_mode = new HashTable<string, string> (str_hash, str_equal);
        public string[] recent_searches = {};
        public string? current_site = null;
        // preferences (S1)
        public string appearance = "system";   // system, light, dark
        public bool high_contrast = false;
        public string language = "system";     // system, en, de
        public double text_scale = 1.0;        // 0.85 .. 2.0
        public int64 cache_limit_mb = 200;
        public bool data_saver = false;
        public int64 last_media_parent = 0;

        public signal void changed ();

        public Store (string path) {
            this.path = path;
        }

        public static string default_path (string app_id) {
            return Path.build_filename (Environment.get_user_data_dir (), app_id, "state.json");
        }

        /** Loads the file and merges the sites of the configuration (they come first, in their order). */
        public void load (AppConfig config) {
            try {
                string text;
                if (FileUtils.get_contents (path, out text)) read (text);
            } catch (Error e) {
                if (!(e is FileError.NOENT)) warning ("state %s: %s", path, e.message);
            }
            var merged = new GenericArray<Site> ();
            foreach (var sc in config.sites.data) {
                var s = new Site ();
                s.id = sc.id; s.name = sc.name; s.base_url = sc.base_url; s.siteaccess = sc.siteaccess;
                s.client_id = sc.client_id; s.redirect_uri = sc.redirect_uri; s.builtin = true;
                merged.add (s);
            }
            if (config.allow_user_sites) {
                foreach (var s in sites.data) if (!s.builtin && find_in (merged, s.id) == null) merged.add (s);
            }
            sites = merged;
            if (current_site == null || site (current_site) == null)
                current_site = site (config.default_site) != null ? config.default_site : (sites.length > 0 ? sites[0].id : null);
        }

        static Site? find_in (GenericArray<Site> list, string id) {
            foreach (var s in list.data) if (s.id == id) return s;
            return null;
        }

        public Site? site (string? id) {
            return id == null ? null : find_in (sites, id);
        }

        void read (string text) throws Error {
            var p = new Json.Parser ();
            p.load_from_data (text);
            var o = p.get_root ().get_object ();
            if (o.has_member ("sites")) o.get_array_member ("sites").foreach_element ((a, i, e) => {
                var so = e.get_object ();
                var s = new Site ();
                s.id = so.get_string_member ("id");
                s.name = so.get_string_member_with_default ("name", s.id);
                s.base_url = so.get_string_member ("baseUrl");
                s.siteaccess = so.has_member ("siteaccess") && !so.get_member ("siteaccess").is_null () ? so.get_string_member ("siteaccess") : null;
                s.client_id = so.get_string_member_with_default ("clientId", "exponential-app");
                s.redirect_uri = so.has_member ("redirectUri") && !so.get_member ("redirectUri").is_null () ? so.get_string_member ("redirectUri") : null;
                sites.add (s);
            });
            if (o.has_member ("bookmarks")) o.get_array_member ("bookmarks").foreach_element ((a, i, e) => {
                var bo = e.get_object ();
                var b = new Bookmark ();
                b.site_id = bo.get_string_member ("siteId");
                b.content_id = bo.get_int_member ("contentId");
                b.location_id = bo.get_int_member_with_default ("locationId", 0);
                b.name = bo.get_string_member_with_default ("name", "");
                b.class_identifier = bo.get_string_member_with_default ("classIdentifier", "");
                b.added_at = bo.get_int_member_with_default ("addedAt", 0);
                bookmarks.add (b);
            });
            if (o.has_member ("drafts")) o.get_array_member ("drafts").foreach_element ((a, i, e) => {
                var d0 = e.get_object ();
                var d = new DraftRef ();
                d.local_id = d0.get_string_member_with_default ("localId", Uuid.string_random ());
                d.site_id = d0.get_string_member ("siteId");
                d.content_id = d0.get_int_member_with_default ("contentId", 0);
                d.version = d0.get_int_member_with_default ("version", 0);
                d.parent_location_id = d0.get_int_member_with_default ("parentLocationId", 0);
                d.language = d0.get_string_member_with_default ("language", "");
                d.class_identifier = d0.get_string_member_with_default ("classIdentifier", "");
                d.name = d0.get_string_member_with_default ("name", "");
                d.modified = d0.get_int_member_with_default ("modified", 0);
                d.local_only = d0.get_boolean_member_with_default ("localOnly", false);
                d.pending_save = d0.get_boolean_member_with_default ("pendingSave", false);
                d.form = d0.has_member ("form") && d0.get_member ("form").get_node_type () == Json.NodeType.OBJECT ? d0.get_object_member ("form") : null;
                drafts.add (d);
            });
            if (o.has_member ("lastMode")) {
                var lm = o.get_object_member ("lastMode");
                foreach (var k in lm.get_members ()) last_mode.insert (k, lm.get_string_member (k));
            }
            if (o.has_member ("recentSearches")) {
                string[] r = {};
                o.get_array_member ("recentSearches").foreach_element ((a, i, e) => r += e.get_string ());
                recent_searches = r;
            }
            current_site = o.has_member ("currentSite") && !o.get_member ("currentSite").is_null () ? o.get_string_member ("currentSite") : null;
            appearance = o.get_string_member_with_default ("appearance", appearance);
            high_contrast = o.get_boolean_member_with_default ("highContrast", false);
            language = o.get_string_member_with_default ("language", language);
            text_scale = o.get_double_member_with_default ("textScale", 1.0).clamp (0.85, 2.0);
            cache_limit_mb = o.get_int_member_with_default ("cacheLimitMb", 200).clamp (50, 2048);
            data_saver = o.get_boolean_member_with_default ("dataSaver", false);
            last_media_parent = o.get_int_member_with_default ("lastMediaParent", 0);
        }

        public void save () {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("sites").begin_array ();
            foreach (var s in sites.data) {
                if (s.builtin) continue;
                b.begin_object ();
                b.set_member_name ("id").add_string_value (s.id);
                b.set_member_name ("name").add_string_value (s.name);
                b.set_member_name ("baseUrl").add_string_value (s.base_url);
                if (s.siteaccess != null) b.set_member_name ("siteaccess").add_string_value (s.siteaccess);
                b.set_member_name ("clientId").add_string_value (s.client_id);
                if (s.redirect_uri != null) b.set_member_name ("redirectUri").add_string_value (s.redirect_uri);
                b.end_object ();
            }
            b.end_array ();
            b.set_member_name ("bookmarks").begin_array ();
            foreach (var bm in bookmarks.data) {
                b.begin_object ();
                b.set_member_name ("siteId").add_string_value (bm.site_id);
                b.set_member_name ("contentId").add_int_value (bm.content_id);
                b.set_member_name ("locationId").add_int_value (bm.location_id);
                b.set_member_name ("name").add_string_value (bm.name);
                b.set_member_name ("classIdentifier").add_string_value (bm.class_identifier ?? "");
                b.set_member_name ("addedAt").add_int_value (bm.added_at);
                b.end_object ();
            }
            b.end_array ();
            b.set_member_name ("drafts").begin_array ();
            foreach (var d in drafts.data) {
                b.begin_object ();
                b.set_member_name ("localId").add_string_value (d.local_id);
                b.set_member_name ("siteId").add_string_value (d.site_id);
                b.set_member_name ("contentId").add_int_value (d.content_id);
                b.set_member_name ("version").add_int_value (d.version);
                b.set_member_name ("parentLocationId").add_int_value (d.parent_location_id);
                b.set_member_name ("language").add_string_value (d.language);
                b.set_member_name ("classIdentifier").add_string_value (d.class_identifier);
                b.set_member_name ("name").add_string_value (d.name);
                b.set_member_name ("modified").add_int_value (d.modified);
                b.set_member_name ("localOnly").add_boolean_value (d.local_only);
                b.set_member_name ("pendingSave").add_boolean_value (d.pending_save);
                if (d.form != null) {
                    var n = new Json.Node (Json.NodeType.OBJECT);
                    n.set_object (d.form);
                    b.set_member_name ("form").add_value (n);
                }
                b.end_object ();
            }
            b.end_array ();
            b.set_member_name ("lastMode").begin_object ();
            last_mode.foreach ((k, v) => b.set_member_name (k).add_string_value (v));
            b.end_object ();
            b.set_member_name ("recentSearches").begin_array ();
            foreach (var r in recent_searches) b.add_string_value (r);
            b.end_array ();
            if (current_site != null) b.set_member_name ("currentSite").add_string_value (current_site);
            b.set_member_name ("appearance").add_string_value (appearance);
            b.set_member_name ("highContrast").add_boolean_value (high_contrast);
            b.set_member_name ("language").add_string_value (language);
            b.set_member_name ("textScale").add_double_value (text_scale);
            b.set_member_name ("cacheLimitMb").add_int_value (cache_limit_mb);
            b.set_member_name ("dataSaver").add_boolean_value (data_saver);
            b.set_member_name ("lastMediaParent").add_int_value (last_media_parent);
            b.end_object ();
            var gen = new Json.Generator ();
            gen.pretty = true;
            gen.set_root (b.get_root ());
            try {
                DirUtils.create_with_parents (Path.get_dirname (path), 0700);
                FileUtils.set_contents_full (path, gen.to_data (null), -1, FileSetContentsFlags.CONSISTENT, 0600);
            } catch (Error e) {
                warning ("state %s: %s", path, e.message);
            }
            changed ();
        }

        // ---- bookmarks (R5, local) ----
        public Bookmark? bookmark (string site_id, int64 content_id) {
            foreach (var b in bookmarks.data) if (b.site_id == site_id && b.content_id == content_id) return b;
            return null;
        }

        public bool toggle_bookmark (string site_id, int64 content_id, int64 location_id, string name, string? class_identifier) {
            var b = bookmark (site_id, content_id);
            if (b != null) {
                bookmarks.remove (b);
                save ();
                return false;
            }
            b = new Bookmark ();
            b.site_id = site_id; b.content_id = content_id; b.location_id = location_id; b.name = name;
            b.class_identifier = class_identifier; b.added_at = get_real_time () / 1000000;
            bookmarks.insert (0, b);
            save ();
            return true;
        }

        // ---- recent searches (R4: max 20, newest first) ----
        public void remember_search (string q) {
            var t = q.strip ();
            if (t.length < 2) return;
            string[] r = { t };
            foreach (var s in recent_searches) if (s != t && r.length < 20) r += s;
            recent_searches = r;
            save ();
        }

        public void clear_searches () {
            recent_searches = {};
            save ();
        }

        // ---- drafts index (E1) ----
        public GenericArray<DraftRef> drafts_of (string site_id) {
            var list = new GenericArray<DraftRef> ();
            foreach (var d in drafts.data) if (d.site_id == site_id) list.add (d);
            list.sort ((a, b) => (int) (b.modified - a.modified).clamp (-1, 1));
            return list;
        }

        /**
         * The drafts of this device merged with GET /editorial/my-drafts of the site (spec E1): a draft both know
         * (same object and version) is listed once, with the site's name and time; drafts only the site knows are
         * added; drafts only this device knows stay. Newest first. Nothing is saved.
         */
        public GenericArray<DraftRef> merge_server_drafts (string site_id, Json.Node page) {
            var list = drafts_of (site_id);
            if (page.get_node_type () != Json.NodeType.OBJECT || !page.get_object ().has_member ("items")) return list;
            var items = page.get_object ().get_member ("items");
            if (items.get_node_type () != Json.NodeType.ARRAY) return list;
            foreach (var e in items.get_array ().get_elements ()) {
                if (e.get_node_type () != Json.NodeType.OBJECT) continue;
                var o = e.get_object ();
                var id = o.get_int_member_with_default ("objectId", 0);
                var version = o.get_int_member_with_default ("version", 0);
                if (id <= 0 || version <= 0) continue;
                DraftRef? known = null;
                foreach (var d in list.data) if (d.content_id == id && d.version == version) { known = d; break; }
                var modified_iso = o.get_string_member_with_default ("modified", "");
                var dt = modified_iso != "" ? new DateTime.from_iso8601 (modified_iso, new TimeZone.utc ()) : null;
                if (known == null) {
                    known = new DraftRef ();
                    known.local_id = "server-%lld-%lld".printf (id, version);
                    known.site_id = site_id;
                    known.content_id = id;
                    known.version = version;
                    known.language = o.get_string_member_with_default ("language", "");
                    known.class_identifier = o.get_string_member_with_default ("classIdentifier", "");
                    known.name = o.get_string_member_with_default ("name", "");
                    known.modified = dt != null ? dt.to_unix () : 0;
                    known.local_only = false;
                    list.add (known);
                } else {
                    if (known.name == "") known.name = o.get_string_member_with_default ("name", "");
                    if (dt != null && dt.to_unix () > known.modified && !known.pending_save) known.modified = dt.to_unix ();
                }
            }
            list.sort ((a, b) => (int) (b.modified - a.modified).clamp (-1, 1));
            return list;
        }

        public void forget_site (string site_id) {
            for (int i = (int) bookmarks.length - 1; i >= 0; i--) if (bookmarks[i].site_id == site_id) bookmarks.remove_index (i);
            for (int i = (int) drafts.length - 1; i >= 0; i--) if (drafts[i].site_id == site_id) drafts.remove_index (i);
            last_mode.remove (site_id);
        }
    }
}
