// SPDX-License-Identifier: GPL-2.0-or-later
// The application: one instance (a second start and the sign-in callback reach the running one), the brand
// colors of the white-label configuration, appearance preferences, and the app-wide actions.

namespace Exp {

    public class Application : Adw.Application {
        public AppConfig config;
        public Store store;
        public Workspace workspace;
        Window? window = null;
        Gtk.CssProvider brand = new Gtk.CssProvider ();
        Gtk.CssProvider contrast = new Gtk.CssProvider ();
        int base_dpi = 0;

        public Application () {
            Object (application_id: APP_ID, flags: ApplicationFlags.HANDLES_OPEN, resource_base_path: RESOURCE_PATH);
        }

        protected override void startup () {
            base.startup ();
            config = AppConfig.from_resource (RESOURCE_PATH + "/app.config.json");
            store = new Store (Store.default_path (APP_ID));
            store.load (config);
            Cache? cache = null;
            if (config.offline) {
                try {
                    cache = new Cache (Path.build_filename (Environment.get_user_cache_dir (), APP_ID, "cache.sqlite"));
                    cache.limit_bytes = store.cache_limit_mb * 1024 * 1024;
                } catch (Error e) {
                    warning ("offline cache: %s", e.message);
                }
            }
            var http = new Soup.Session ();
            http.user_agent = "ExponentialApp/%s (GNOME; %s)".printf (VERSION, APP_ID);
            http.timeout = 30;
            Images.init (http, APP_ID);
            Images.get_default ().data_saver = store.data_saver;
            var secrets = new SecretStore (APP_ID);
            var sign_in = new SignIn (config.redirect_uri ());
            workspace = new Workspace (config, store, cache, secrets, http, sign_in);
            workspace.capabilities_changed.connect (() => {
                new DraftSaver (workspace).flush_pending.begin ((o, r) => {
                    var n = ((DraftSaver) o).flush_pending.end (r);
                    if (n > 0) workspace.toast (ngettext ("%d waiting draft was saved.", "%d waiting drafts were saved.", n).printf (n));
                });
            });

            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), brand, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), contrast, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
            style_manager.notify["dark"].connect (apply_brand);
            base_dpi = Gtk.Settings.get_default ().gtk_xft_dpi;
            apply_appearance ();

            add_action_entries ({
                { "quit", () => quit () },
                { "about", show_about },
                { "preferences", () => { if (window != null) new PreferencesDialog (window).present (window); } },
                { "add-site", () => { if (window != null) new AddSiteDialog (window).present (window); } },
                { "manage-sites", () => {
                    if (window == null) return;
                    var d = new PreferencesDialog (window);
                    d.present (window);
                    d.visible_page_name = null;
                } },
                { "switch-site", (a, p) => workspace.open_site.begin (p.get_string ()), "s" }
            }, this);
        }

        /** The accent colors from brand.primary, shifted until they reach 4.5:1 (spec 11). */
        void apply_brand () {
            Rgb primary;
            if (!Rgb.parse (config.primary, out primary)) Rgb.parse ("#1F5FD6", out primary);
            Rgb white, light_bg, dark_bg, fg_light, fg_dark, bg_white;
            Rgb.parse ("#FFFFFF", out white);
            Rgb.parse ("#FFFFFF", out light_bg);
            Rgb.parse ("#0E1116", out dark_bg);
            Contrast.shift (primary, light_bg, 4.5, out fg_light);
            Contrast.shift (primary, dark_bg, 4.5, out fg_dark);
            Contrast.shift (primary, white, 4.5, out bg_white);
            var dark = style_manager.dark;
            var css = "@define-color accent_bg_color %s;\n@define-color accent_fg_color #FFFFFF;\n@define-color accent_color %s;\n".printf (
                bg_white.to_hex (), dark ? fg_dark.to_hex () : fg_light.to_hex ());
            if (config.font_family != null && config.font_family != "") css += "window { font-family: \"%s\"; }\n".printf (config.font_family.replace ("\"", ""));
            brand.load_from_string (css);
        }

        /** Style, high contrast and text size from the preferences (S1). */
        public void apply_appearance () {
            switch (store.appearance) {
            case "light": style_manager.color_scheme = Adw.ColorScheme.FORCE_LIGHT; break;
            case "dark": style_manager.color_scheme = Adw.ColorScheme.FORCE_DARK; break;
            default: style_manager.color_scheme = Adw.ColorScheme.DEFAULT; break;
            }
            contrast.load_from_string (store.high_contrast || style_manager.high_contrast ? HIGH_CONTRAST_CSS : "");
            var settings = Gtk.Settings.get_default ();
            if (base_dpi > 0) settings.gtk_xft_dpi = (int) (base_dpi * store.text_scale);
            apply_brand ();
        }

        const string HIGH_CONTRAST_CSS = """
            .dim-label, .caption { opacity: 1; }
            .card, .boxed-list, entry, button:not(.flat) { border: 1px solid currentColor; }
            .exp-tag { border: 1px solid currentColor; }
        """;

        protected override void activate () {
            if (window == null) {
                window = new Window (this, workspace);
                if (store.current_site != null) workspace.open_site.begin (store.current_site);
            }
            window.present ();
        }

        protected override void open (File[] files, string hint) {
            activate ();
            foreach (var f in files) {
                var uri = f.get_uri ();
                if (workspace.sign_in.handle_callback (uri)) continue;
                window.navigate (Route.parse (uri, config.url_scheme));
            }
        }

        void show_about () {
            var about = new Adw.AboutDialog ();
            about.application_name = config.name;
            about.application_icon = APP_ID;
            about.version = VERSION;
            about.developer_name = _("The Exponential Project");
            about.license_type = Gtk.License.GPL_2_0;
            about.website = config.source_url;
            about.support_url = config.support_url;
            about.issue_url = config.source_url + "/issues";
            about.comments = _("Read, edit and run the content of any Exponential site. No tracking, no analytics.");
            about.copyright = "© 1998–2026 Exponential Foundation and 7x";
            about.translator_credits = _("translator-credits");
            about.add_link (_("Privacy"), config.privacy_url);
            about.add_legal_section ("GTK", "© The GTK Team", Gtk.License.LGPL_2_1, null);
            about.add_legal_section ("libadwaita", "© The GNOME Project", Gtk.License.LGPL_2_1, null);
            about.add_legal_section ("libsoup", "© The GNOME Project", Gtk.License.LGPL_2_1, null);
            about.add_legal_section ("json-glib", "© Emmanuele Bassi", Gtk.License.LGPL_2_1, null);
            about.add_legal_section ("libsecret", "© The GNOME Project", Gtk.License.LGPL_2_1, null);
            about.add_legal_section ("SQLite", null, Gtk.License.CUSTOM, "Public domain");
            about.add_legal_section ("exponentialcms-client-vala", "© Exponential Foundation and 7x", Gtk.License.CUSTOM,
                "MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later");
            about.present (window);
        }
    }
}
