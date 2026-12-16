// SPDX-License-Identifier: GPL-2.0-or-later
// S2 About (spec section 4): program, version from the build-info file, copyright, the full license text, credits,
// support, extending, building your own, links. Every value comes from build_info.json or the configuration.

namespace Exp {

    public class BuildInfo : Object {
        public string version = VERSION;
        public string line = "";
        public string? branch = null;
        public string? commit = null;
        public string? tag = null;
        public string released = "";
        public string build_date = "";
        public string[] contributors = {};

        public static BuildInfo load () {
            var b = new BuildInfo ();
            try {
                var bytes = resources_lookup_data (RESOURCE_PATH + "/build_info.json", ResourceLookupFlags.NONE);
                var p = new Json.Parser ();
                p.load_from_data ((string) bytes.get_data (), (ssize_t) bytes.get_size ());
                var o = p.get_root ().get_object ();
                b.version = Ui.str (o, "version", VERSION);
                b.line = Ui.str (o, "line");
                b.branch = Ui.str (o, "branch") != "" ? Ui.str (o, "branch") : null;
                b.commit = Ui.str (o, "commit") != "" ? Ui.str (o, "commit") : null;
                b.tag = Ui.str (o, "tag") != "" ? Ui.str (o, "tag") : null;
                b.released = Ui.str (o, "released");
                b.build_date = Ui.str (o, "buildDate");
                if (o.has_member ("contributors") && o.get_member ("contributors").get_node_type () == Json.NodeType.ARRAY) {
                    string[] c = {};
                    o.get_array_member ("contributors").foreach_element ((a, i, e) => c += e.get_string ());
                    b.contributors = c;
                }
            } catch (Error e) {
                warning ("build info: %s", e.message);
            }
            return b;
        }

        public string branch_version () {
            string[] parts = { line };
            if (branch != null) parts += branch;
            if (commit != null) parts += commit;
            return string.joinv (" · ", parts);
        }

        public string release_version () {
            return tag ?? _("Development build");
        }

        public int build_year () {
            var y = build_date.length >= 4 ? int.parse (build_date.substring (0, 4)) : 0;
            return y > 0 ? y : new DateTime.now_utc ().get_year ();
        }
    }

    public class AboutPage : Page {
        BuildInfo info;

        public AboutPage (Window win) {
            base (win, _("About %s").printf (win.config.name), "about");
            info = BuildInfo.load ();
            var page = new Adw.PreferencesPage ();
            var cfg = win.config;

            // 1. program
            var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            head.margin_top = 12;
            var icon = new Gtk.Image.from_icon_name (APP_ID);
            icon.pixel_size = 128;
            icon.accessible_role = Gtk.AccessibleRole.PRESENTATION;
            head.append (icon);
            var name = Ui.label (cfg.name, { "title-1" });
            name.halign = Gtk.Align.CENTER;
            name.accessible_role = Gtk.AccessibleRole.HEADING;
            head.append (name);
            var built_on = Ui.label (_("Built on the Exponential App"), { "dim-label" });
            built_on.halign = Gtk.Align.CENTER;
            head.append (built_on);
            var g0 = new Adw.PreferencesGroup ();
            g0.add (head);
            page.add (g0);

            // 2. version
            var gv = new Adw.PreferencesGroup ();
            gv.title = _("Version");
            var copy = new Gtk.Button.from_icon_name ("edit-copy-symbolic");
            copy.add_css_class ("flat");
            copy.tooltip_text = _("Copy Version");
            copy.update_property (Gtk.AccessibleProperty.LABEL, _("Copy Version"), -1);
            copy.clicked.connect (() => {
                win.get_clipboard ().set_text (version_lines ());
                win.toast (_("Version copied."));
            });
            gv.header_suffix = copy;
            gv.add (row (_("Version"), info.version));
            gv.add (row (_("Branch Version"), info.branch_version ()));
            gv.add (row (_("Release"), info.release_version ()));
            gv.add (row (info.tag != null ? _("Release Date") : _("Build Date"), info.released));
            gv.update_property (Gtk.AccessibleProperty.DESCRIPTION, version_lines ().replace ("\n", "; "), -1);
            page.add (gv);

            // 3. documentation, 4. try it online (owner: directly under the version, doc.exponential.earth first)
            page.add (DocLinks.documentation_group (cfg, (url) => win.open_uri (url)));
            page.add (DocLinks.try_online_group (cfg, (url) => win.open_uri (url)));

            // 5. copyright, 6. license
            var gc = new Adw.PreferencesGroup ();
            gc.title = _("Copyright and License");
            gc.add (row (_("Copyright"), _("Copyright (C) %d - %d %s and contributors").printf (cfg.copyright_start_year, info.build_year (), cfg.copyright_holder)));
            var lic = new Adw.ActionRow ();
            lic.title = _("License");
            lic.subtitle = _("GNU General Public License v2.0 or later (GPL-2.0-or-later)");
            lic.activatable = true;
            lic.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
            lic.activated.connect (() => win.push (new LicensePage (win)));
            gc.add (lic);
            page.add (gc);

            // 7. credits
            var gr = new Adw.PreferencesGroup ();
            gr.title = _("Credits");
            gr.add (row ("7x", _("Development and maintenance")));
            gr.add (row (_("Contributors"), string.joinv (", ", info.contributors)));
            gr.add (row (_("The Exponential Community"), _("Everyone who builds, tests and translates Exponential")));
            var oss = new Adw.ExpanderRow ();
            oss.title = _("Open-Source Components");
            foreach (var c in new string[] {
                "GTK|LGPL-2.1-or-later", "libadwaita|LGPL-2.1-or-later", "GLib, GIO|LGPL-2.1-or-later",
                "libsoup|LGPL-2.0-or-later", "json-glib|LGPL-2.1-or-later", "libsecret|LGPL-2.1-or-later",
                "SQLite|Public Domain", "exponentialcms-client-vala|MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later" }) {
                var parts = c.split ("|");
                oss.add_row (row (parts[0], parts[1]));
            }
            gr.add (oss);
            page.add (gr);

            // 8. support
            var gs = new Adw.PreferencesGroup ();
            gs.title = _("Support");
            gs.add (link (_("Forum"), cfg.forum_url));
            gs.add (link (_("eZpedia"), cfg.wiki_url));
            gs.add (link (_("Report an Issue"), cfg.issues_url));
            gs.add (link (_("Commercial Support by 7x"), cfg.commercial_url));
            page.add (gs);

            // 9. extending, 10. build your own
            var ge = new Adw.PreferencesGroup ();
            ge.title = _("Extending");
            ge.add (row (_("White-Label Configuration"), "config/app.config.json"));
            ge.add (row (_("A Field Editor for a Datatype"), _("src/ui/editors.vala (Editors.create), spec section 9")));
            ge.add (row (_("Client Libraries"), "exponentialcms-client-vala, exponentialcms-client-qt, exponentialcms_client (Dart), Swift, Kotlin, TypeScript"));
            page.add (ge);
            var gb = new Adw.PreferencesGroup ();
            gb.title = _("Build Your Own");
            gb.description = _("Clone the repository, edit config/app.config.json, run python3 apps/flutter/tool/rebrand.py, then build with the commands of apps/gnome/README.md (meson setup build -Dapp_config=…). Store steps: store/OWNER-CHECKLIST.md.");
            gb.add (link (_("Source Code"), cfg.source_url));
            page.add (gb);

            // 11. links
            var gl = new Adw.PreferencesGroup ();
            gl.title = _("Links");
            gl.add (link (_("Website"), cfg.website_url));
            gl.add (link (_("Documentation"), cfg.docs_url));
            gl.add (link (_("Privacy"), cfg.privacy_url));
            page.add (gl);
            set_body (page);
        }

        string version_lines () {
            return "%s %s\n%s\n%s\n%s".printf (win.config.name, info.version, info.branch_version (), info.release_version (), info.released);
        }

        Adw.ActionRow row (string title, string value) {
            var r = new Adw.ActionRow ();
            r.title = title;
            r.subtitle = Markup.escape_text (value);
            r.subtitle_selectable = true;
            r.add_css_class ("property");
            return r;
        }

        Adw.ActionRow link (string title, string url) {
            var r = new Adw.ActionRow ();
            r.title = title;
            r.subtitle = Markup.escape_text (url);
            r.activatable = true;
            var icon = new Gtk.Image.from_icon_name ("adw-external-link-symbolic");
            icon.accessible_role = Gtk.AccessibleRole.PRESENTATION;
            r.add_suffix (icon);
            r.update_property (Gtk.AccessibleProperty.DESCRIPTION, _("Link, opens %s in the browser").printf (url), -1);
            r.activated.connect (() => win.open_uri (url));
            return r;
        }
    }

    /** The full license text, bundled (spec S2: never only a link). */
    public class LicensePage : Page {
        public LicensePage (Window win) {
            base (win, _("License"), "license");
            var view = new Gtk.TextView ();
            view.editable = false;
            view.cursor_visible = false;
            view.monospace = true;
            view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
            view.top_margin = view.bottom_margin = view.left_margin = view.right_margin = 18;
            view.update_property (Gtk.AccessibleProperty.LABEL, _("License text"), -1);
            try {
                var b = resources_lookup_data (RESOURCE_PATH + "/LICENSE.txt", ResourceLookupFlags.NONE);
                view.buffer.text = (string) b.get_data ();
            } catch (Error e) {
                view.buffer.text = "GPL-2.0-or-later";
            }
            var s = new Gtk.ScrolledWindow ();
            s.child = view;
            set_body (s);
        }
    }
}
