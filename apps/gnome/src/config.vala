// SPDX-License-Identifier: GPL-2.0-or-later
// The white-label configuration (docs/spec.md, section 14): built into the app as a resource; missing keys take the
// defaults of the spec, unknown keys are ignored with a warning.

namespace Exp {

    public class SiteConfig : Object {
        public string id { get; set; default = ""; }
        public string name { get; set; default = ""; }
        public string base_url { get; set; default = ""; }
        public string? siteaccess { get; set; default = null; }
        public string client_id { get; set; default = "exponential-app"; }
        /**
         * The redirect URI the site registered for the app, when it is not the custom scheme of the configuration:
         * a loopback address (http://127.0.0.1:<port>/oauth/callback) answered by the app itself. Null: the scheme.
         */
        public string? redirect_uri { get; set; default = null; }
    }

    public class AppConfig : Object {
        public string name = "Exponential";
        public string short_name = "Exponential";
        public string bundle_id = "earth.exponential.app";
        public string url_scheme = "earth.exponential.app";
        public string web_origin = "https://app.exponential.earth";
        public string support_url = "https://exponential.earth/support";
        public string privacy_url = "https://exponential.earth/privacy";
        public string source_url = "https://github.com/se7enxweb/exponential-app";
        public string copyright_holder = "Exponential Foundation and 7x";
        public int copyright_start_year = 1998;
        public string forum_url = "https://share.exponential.earth";
        public string wiki_url = "https://ezpedia.exponential.earth";
        public string issues_url = "https://github.com/se7enxweb/exponential-app/issues";
        public string commercial_url = "https://se7enx.com";
        public string website_url = "https://exponential.earth";
        public string docs_url = "https://doc.exponential.earth";
        public string headless_guide_url = "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md";
        public string oauth_guide_url = "https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md";
        public string flutter_web_url = "https://se7enxweb.github.io/exponential-app/";
        public string web_app_url = "https://se7enxweb.github.io/exponential-app/web/";
        public string web_app_about_url = "https://se7enxweb.github.io/exponential-app/web/about";
        public string primary = "#F15A28";
        public string secondary = "#1F5FD6";
        public string? font_family = null;
        public string default_site = "demo";
        public bool allow_user_sites = true;
        public GenericArray<SiteConfig> sites = new GenericArray<SiteConfig> ();
        public bool mode_reader = true;
        public bool mode_editor = true;
        public bool mode_admin = true;
        public bool offline = true;
        public bool bookmarks = true;
        public bool share = true;
        public bool require_alt_text = true;
        public int64 default_parent_location_id = 0;
        public string image_alias = "large";
        public string thumbnail_alias = "small";
        public string[] locales = { "en", "de" };
        public string default_locale = "en";
        /** Unknown keys found while reading, as dotted paths. */
        public GenericArray<string> warnings = new GenericArray<string> ();

        public string redirect_uri () {
            return url_scheme + ":/oauth/callback";
        }

        public static AppConfig defaults () {
            var c = new AppConfig ();
            var demo = new SiteConfig ();
            demo.id = "demo";
            demo.name = "Exponential Demo";
            demo.base_url = "https://demo.exponential.earth";
            c.sites.add (demo);
            return c;
        }

        public static AppConfig from_resource (string path) {
            try {
                var bytes = resources_lookup_data (path, ResourceLookupFlags.NONE);
                return parse ((string) bytes.get_data (), (ssize_t) bytes.get_size ());
            } catch (Error e) {
                warning ("white-label configuration %s: %s", path, e.message);
                return defaults ();
            }
        }

        public static AppConfig parse (string text, ssize_t length = -1) throws Error {
            var parser = new Json.Parser ();
            parser.load_from_data (text, length);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT)
                throw new IOError.INVALID_DATA ("the configuration is not a JSON object");
            var c = defaults ();
            var o = root.get_object ();
            c.check (o, "", { "$schema", "app", "brand", "support", "sites", "modes", "features", "media", "locales", "defaultLocale" });

            var app = c.obj (o, "app", { "name", "shortName", "bundleId", "urlScheme", "webOrigin", "supportUrl", "privacyUrl", "sourceUrl",
                                                 "copyrightHolder", "copyrightStartYear" });
            if (app != null) {
                c.name = str (app, "name", c.name);
                c.short_name = str (app, "shortName", c.name);
                c.bundle_id = str (app, "bundleId", c.bundle_id);
                c.url_scheme = str (app, "urlScheme", c.url_scheme);
                c.web_origin = str (app, "webOrigin", c.web_origin);
                c.support_url = str (app, "supportUrl", c.support_url);
                c.privacy_url = str (app, "privacyUrl", c.privacy_url);
                c.source_url = str (app, "sourceUrl", c.source_url);
                c.copyright_holder = str (app, "copyrightHolder", c.copyright_holder);
                if (app.has_member ("copyrightStartYear") && app.get_member ("copyrightStartYear").get_value_type () == typeof (int64))
                    c.copyright_start_year = (int) app.get_int_member ("copyrightStartYear");
            }
            var support = c.obj (o, "support", { "forumUrl", "wikiUrl", "issuesUrl", "commercialUrl", "websiteUrl", "docsUrl",
                                                 "headlessGuideUrl", "oauthGuideUrl", "flutterWebUrl", "webAppUrl", "webAppAboutUrl" });
            if (support != null) {
                c.forum_url = str (support, "forumUrl", c.forum_url);
                c.wiki_url = str (support, "wikiUrl", c.wiki_url);
                c.issues_url = str (support, "issuesUrl", c.issues_url);
                c.commercial_url = str (support, "commercialUrl", c.commercial_url);
                c.website_url = str (support, "websiteUrl", c.website_url);
                c.docs_url = str (support, "docsUrl", c.docs_url);
                c.headless_guide_url = str (support, "headlessGuideUrl", c.headless_guide_url);
                c.oauth_guide_url = str (support, "oauthGuideUrl", c.oauth_guide_url);
                c.flutter_web_url = str (support, "flutterWebUrl", c.flutter_web_url);
                c.web_app_url = str (support, "webAppUrl", c.web_app_url);
                c.web_app_about_url = str (support, "webAppAboutUrl", c.web_app_about_url);
            }
            var brand = c.obj (o, "brand", { "primary", "secondary", "logo", "logoDark", "appIcon", "fontFamily" });
            if (brand != null) {
                c.primary = str (brand, "primary", c.primary);
                c.secondary = str (brand, "secondary", c.secondary);
                c.font_family = str (brand, "fontFamily", null);
            }
            var sites = c.obj (o, "sites", { "default", "allowUserSites", "list" });
            if (sites != null) {
                c.default_site = str (sites, "default", c.default_site);
                c.allow_user_sites = boolean (sites, "allowUserSites", c.allow_user_sites);
                if (sites.has_member ("list") && sites.get_member ("list").get_node_type () == Json.NodeType.ARRAY) {
                    c.sites = new GenericArray<SiteConfig> ();
                    int i = 0;
                    sites.get_array_member ("list").foreach_element ((a, idx, e) => {
                        if (e.get_node_type () != Json.NodeType.OBJECT) return;
                        var so = e.get_object ();
                        c.check (so, "sites.list[%d].".printf (i++), { "id", "name", "baseUrl", "siteaccess", "oauth", "logo", "color" });
                        var s = new SiteConfig ();
                        s.id = str (so, "id", "");
                        s.name = str (so, "name", s.id);
                        s.base_url = str (so, "baseUrl", "");
                        s.siteaccess = str (so, "siteaccess", null);
                        if (so.has_member ("oauth") && so.get_member ("oauth").get_node_type () == Json.NodeType.OBJECT) {
                            var oa = so.get_object_member ("oauth");
                            s.client_id = str (oa, "clientId", s.client_id);
                            s.redirect_uri = str (oa, "redirectUri", null);
                        }
                        if (s.id != "" && s.base_url != "") c.sites.add (s);
                    });
                }
            }
            var modes = c.obj (o, "modes", { "reader", "editor", "admin" });
            if (modes != null) {
                c.mode_reader = boolean (modes, "reader", true);
                c.mode_editor = boolean (modes, "editor", true);
                c.mode_admin = boolean (modes, "admin", true);
            }
            var features = c.obj (o, "features", { "offline", "bookmarks", "share", "requireAltText" });
            if (features != null) {
                c.offline = boolean (features, "offline", true);
                c.bookmarks = boolean (features, "bookmarks", true);
                c.share = boolean (features, "share", true);
                c.require_alt_text = boolean (features, "requireAltText", true);
            }
            var media = c.obj (o, "media", { "defaultParentLocationId", "imageAlias", "thumbnailAlias" });
            if (media != null) {
                if (media.has_member ("defaultParentLocationId") && !media.get_member ("defaultParentLocationId").is_null ())
                    c.default_parent_location_id = media.get_int_member ("defaultParentLocationId");
                c.image_alias = str (media, "imageAlias", c.image_alias);
                c.thumbnail_alias = str (media, "thumbnailAlias", c.thumbnail_alias);
            }
            if (o.has_member ("locales") && o.get_member ("locales").get_node_type () == Json.NodeType.ARRAY) {
                string[] l = {};
                o.get_array_member ("locales").foreach_element ((a, i, e) => {
                    if (e.get_value_type () == typeof (string)) l += e.get_string ();
                });
                if (l.length > 0) c.locales = l;
            }
            c.default_locale = str (o, "defaultLocale", c.default_locale);
            foreach (var w in c.warnings.data) GLib.message ("white-label configuration: unknown key %s ignored", w);
            return c;
        }

        void check (Json.Object o, string prefix, string[] known) {
            foreach (var m in o.get_members ()) {
                if (!(m in known)) warnings.add (prefix + m);
            }
        }

        Json.Object? obj (Json.Object o, string name, string[] known) {
            if (!o.has_member (name)) return null;
            var n = o.get_member (name);
            if (n.get_node_type () != Json.NodeType.OBJECT) {
                warnings.add (name);
                return null;
            }
            check (n.get_object (), name + ".", known);
            return n.get_object ();
        }

        static string? str (Json.Object o, string name, string? fallback) {
            if (!o.has_member (name)) return fallback;
            var n = o.get_member (name);
            if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string)) return fallback;
            return n.get_string ();
        }

        static bool boolean (Json.Object o, string name, bool fallback) {
            if (!o.has_member (name)) return fallback;
            var n = o.get_member (name);
            if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (bool)) return fallback;
            return n.get_boolean ();
        }
    }
}
