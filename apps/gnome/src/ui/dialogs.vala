// SPDX-License-Identifier: GPL-2.0-or-later
// S1 Settings as a preferences dialog, adding a site (spec 7), and the keyboard shortcuts (spec 12).

namespace Exp {

    /** Adding a site: the address is checked with GET /api/content/v1/version before it is kept (spec 7). */
    public class AddSiteDialog : Adw.Dialog {
        weak Window win;
        Adw.EntryRow url;
        Adw.EntryRow name_row;
        Adw.EntryRow client_id;
        Gtk.Label message;
        Gtk.Button add_btn;
        Gtk.Button check_btn;
        Gtk.Spinner spinner;
        bool checked = false;
        Cancellable? cancellable = null;

        public AddSiteDialog (Window win) {
            this.win = win;
            title = _("Add Site");
            content_width = 480;
            var tv = new Adw.ToolbarView ();
            var hb = new Adw.HeaderBar ();
            hb.show_end_title_buttons = false;
            hb.show_start_title_buttons = false;
            var cancel = new Gtk.Button.with_mnemonic (_("_Cancel"));
            cancel.clicked.connect (() => close ());
            hb.pack_start (cancel);
            add_btn = new Gtk.Button.with_mnemonic (_("_Add"));
            add_btn.add_css_class ("suggested-action");
            add_btn.sensitive = false;
            add_btn.clicked.connect (add);
            hb.pack_end (add_btn);
            tv.add_top_bar (hb);
            var page = new Adw.PreferencesPage ();
            var g = new Adw.PreferencesGroup ();
            g.description = _("The address of an Exponential site (6.0.15 or later) with its content API switched on.");
            url = new Adw.EntryRow ();
            url.title = _("Address");
            url.input_purpose = Gtk.InputPurpose.URL;
            url.text = "https://";
            url.show_apply_button = true;
            url.apply.connect (() => check.begin ());
            url.changed.connect (() => { checked = false; add_btn.sensitive = false; });
            g.add (url);
            page.add (g);
            var g2 = new Adw.PreferencesGroup ();
            name_row = new Adw.EntryRow ();
            name_row.title = _("Name");
            g2.add (name_row);
            client_id = new Adw.EntryRow ();
            client_id.title = _("OAuth Client ID");
            client_id.text = "exponential-app";
            g2.add (client_id);
            page.add (g2);
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            message = Ui.label ("", { "dim-label" });
            message.accessible_role = Gtk.AccessibleRole.STATUS;
            message.margin_start = message.margin_end = 24;
            spinner = new Gtk.Spinner ();
            check_btn = new Gtk.Button.with_mnemonic (_("C_heck Address"));
            check_btn.add_css_class ("pill");
            check_btn.halign = Gtk.Align.CENTER;
            check_btn.clicked.connect (() => check.begin ());
            box.append (page);
            box.append (spinner);
            box.append (message);
            box.append (check_btn);
            box.margin_bottom = 24;
            tv.content = box;
            child = tv;
            focus_widget = url;
        }

        string normalized () {
            var u = url.text.strip ();
            if (!u.contains ("://")) u = "https://" + u;
            while (u.has_suffix ("/")) u = u.substring (0, u.length - 1);
            return u;
        }

        async void check () {
            var u = normalized ();
            if (!u.has_prefix ("https://") && !(APP_ID.has_suffix ("Devel") && u.has_prefix ("http://"))) {
                message.label = _("Only https:// addresses are accepted.");
                message.add_css_class ("error");
                return;
            }
            if (cancellable != null) cancellable.cancel ();
            cancellable = new Cancellable ();
            message.remove_css_class ("error");
            message.label = _("Checking…");
            spinner.spinning = true;
            check_btn.sensitive = false;
            try {
                var v = yield SiteClient.check_site (win.workspace.http, u, cancellable);
                checked = true;
                add_btn.sensitive = true;
                var host = u;
                try { host = Uri.parse (u, UriFlags.NONE).get_host () ?? u; } catch (Error e) { }
                if (name_row.text.strip () == "") name_row.text = host;
                message.label = _("Exponential %s, API version %s. Check the name and add the site.").printf (v.kernel ?? "?", v.api != null ? v.api.to_string () : "?");
            } catch (Error e) {
                message.add_css_class ("error");
                message.label = e.message;
            }
            spinner.spinning = false;
            check_btn.sensitive = true;
        }

        void add () {
            if (!checked) return;
            var store = win.workspace.store;
            var s = new Site ();
            var base_id = normalized ().replace ("https://", "").replace ("http://", "");
            var id = new StringBuilder ();
            foreach (var ch in base_id.down ().to_utf8 ()) id.append_c (ch.isalnum () ? ch : '-');
            s.id = id.str;
            var n = 2;
            while (store.site (s.id) != null) s.id = "%s-%d".printf (id.str, n++);
            s.name = name_row.text.strip () != "" ? name_row.text.strip () : base_id;
            s.base_url = normalized ();
            s.client_id = client_id.text.strip () != "" ? client_id.text.strip () : "exponential-app";
            store.sites.add (s);
            store.save ();
            close ();
            win.workspace.open_site.begin (s.id);
        }
    }

    public class PreferencesDialog : Adw.PreferencesDialog {
        weak Window win;
        Adw.PreferencesGroup sites_group;
        Gtk.ListBox sites_list;
        Adw.ActionRow storage_row;

        public PreferencesDialog (Window win) {
            this.win = win;
            search_enabled = true;
            var store = win.workspace.store;

            // ---- General ----
            var general = new Adw.PreferencesPage ();
            general.title = _("General");
            general.icon_name = "preferences-system-symbolic";
            var look = new Adw.PreferencesGroup ();
            look.title = _("Appearance");
            var scheme = new Adw.ComboRow ();
            scheme.title = _("Style");
            scheme.model = new Gtk.StringList ({ _("Follow System"), _("Light"), _("Dark") });
            scheme.selected = store.appearance == "light" ? 1 : (store.appearance == "dark" ? 2 : 0);
            scheme.notify["selected"].connect (() => {
                store.appearance = scheme.selected == 1 ? "light" : (scheme.selected == 2 ? "dark" : "system");
                store.save ();
                ((Application) win.application).apply_appearance ();
            });
            look.add (scheme);
            var hc = new Adw.SwitchRow ();
            hc.title = _("High Contrast");
            hc.subtitle = _("Stronger borders and text colors in the app");
            hc.active = store.high_contrast;
            hc.notify["active"].connect (() => {
                store.high_contrast = hc.active;
                store.save ();
                ((Application) win.application).apply_appearance ();
            });
            look.add (hc);
            var text_size = new Adw.SpinRow.with_range (85, 200, 5);
            text_size.title = _("Text Size");
            text_size.subtitle = _("Percent of the system text size");
            text_size.value = Math.round (store.text_scale * 100);
            text_size.notify["value"].connect (() => {
                store.text_scale = text_size.value / 100.0;
                store.save ();
                ((Application) win.application).apply_appearance ();
            });
            look.add (text_size);
            general.add (look);

            var lang = new Adw.PreferencesGroup ();
            lang.title = _("Language");
            var lang_row = new Adw.ComboRow ();
            lang_row.title = _("Language of the App");
            lang_row.subtitle = _("Takes effect when the app starts again");
            lang_row.model = new Gtk.StringList ({ _("Follow System"), "English", "Deutsch" });
            lang_row.selected = store.language == "en" ? 1 : (store.language == "de" ? 2 : 0);
            lang_row.notify["selected"].connect (() => {
                store.language = lang_row.selected == 1 ? "en" : (lang_row.selected == 2 ? "de" : "system");
                store.save ();
            });
            lang.add (lang_row);
            general.add (lang);

            var data = new Adw.PreferencesGroup ();
            data.title = _("Data and Offline");
            var saver = new Adw.SwitchRow ();
            saver.title = _("Data Saver");
            saver.subtitle = _("Do not load images over the network");
            saver.active = store.data_saver;
            saver.notify["active"].connect (() => {
                store.data_saver = saver.active;
                Images.get_default ().data_saver = saver.active;
                store.save ();
            });
            data.add (saver);
            var limit = new Adw.ComboRow ();
            limit.title = _("Offline Storage Limit");
            int64[] sizes = { 50, 100, 200, 500, 1024, 2048 };
            var names = new Gtk.StringList (null);
            uint sel = 2;
            for (int i = 0; i < sizes.length; i++) {
                names.append (Format.size (sizes[i] * 1024 * 1024));
                if (sizes[i] == store.cache_limit_mb) sel = i;
            }
            limit.model = names;
            limit.selected = sel;
            limit.notify["selected"].connect (() => {
                store.cache_limit_mb = sizes[limit.selected];
                store.save ();
                if (win.workspace.cache != null) {
                    win.workspace.cache.limit_bytes = store.cache_limit_mb * 1024 * 1024;
                    try { win.workspace.cache.evict (); } catch (Error e) { }
                }
                update_storage ();
            });
            data.add (limit);
            storage_row = new Adw.ActionRow ();
            storage_row.title = _("Storage Used");
            var clear = new Gtk.Button.with_label (_("Clear"));
            clear.valign = Gtk.Align.CENTER;
            clear.tooltip_text = _("Remove saved answers and images; content saved for offline stays");
            clear.clicked.connect (() => {
                try { win.workspace.cache.clear_unpinned (); } catch (Error e) { }
                Images.get_default ().clear ();
                update_storage ();
                add_toast (new Adw.Toast (_("Offline storage cleared.")));
            });
            storage_row.add_suffix (clear);
            data.add (storage_row);
            general.add (data);
            update_storage ();
            add (general);

            // ---- Sites and account ----
            var sites_page = new Adw.PreferencesPage ();
            sites_page.title = _("Sites");
            sites_page.icon_name = "network-server-symbolic";
            sites_group = new Adw.PreferencesGroup ();
            sites_group.title = _("Sites");
            sites_group.description = _("The first site opens when the app starts without one.");
            if (win.config.allow_user_sites) {
                var add_btn = new Gtk.Button.from_icon_name ("list-add-symbolic");
                add_btn.add_css_class ("flat");
                add_btn.tooltip_text = _("Add Site");
                add_btn.clicked.connect (() => { close (); new AddSiteDialog (win).present (win); });
                sites_group.header_suffix = add_btn;
            }
            sites_list = new Gtk.ListBox ();
            sites_list.add_css_class ("boxed-list");
            sites_list.selection_mode = Gtk.SelectionMode.NONE;
            sites_group.add (sites_list);
            sites_page.add (sites_group);
            fill_sites ();

            var account = new Adw.PreferencesGroup ();
            account.title = _("Account on %s").printf (win.workspace.site != null ? win.workspace.site.name : "");
            if (win.workspace.site != null) {
                var who = new Adw.ActionRow ();
                who.title = win.workspace.signed_in () ? (win.workspace.caps.user_name ?? _("Signed in")) : _("Not signed in");
                who.subtitle = win.workspace.signed_in () && win.workspace.caps.login != null ? win.workspace.caps.login : _("Reading works without signing in");
                var btn = new Gtk.Button.with_label (win.workspace.signed_in () ? _("Sign Out") : _("Sign In"));
                btn.valign = Gtk.Align.CENTER;
                btn.clicked.connect (() => {
                    close ();
                    if (win.workspace.signed_in ()) win.workspace.sign_out.begin ();
                    else win.workspace.sign_in_start.begin (win);
                });
                who.add_suffix (btn);
                account.add (who);
                var key = new Adw.PasswordEntryRow ();
                key.title = _("Personal API Key (Advanced)");
                key.show_apply_button = true;
                key.apply.connect (() => {
                    var k = key.text.strip ();
                    if (k == "") return;
                    win.workspace.use_api_key.begin (k, (o, r) => {
                        if (win.workspace.use_api_key.end (r)) { key.text = ""; add_toast (new Adw.Toast (_("The key is used for this site."))); }
                    });
                });
                account.add (key);
                var redirect = new Adw.ActionRow ();
                redirect.title = _("Sign-in Return Address");
                redirect.subtitle = win.workspace.sign_in.redirect_for (win.workspace.site);
                redirect.subtitle_selectable = true;
                redirect.tooltip_text = _("The site administrator registers this address for the app’s OAuth client.");
                account.add (redirect);
            }
            sites_page.add (account);
            add (sites_page);

            var about = new Adw.PreferencesGroup ();
            about.title = _("Help and About");
            var docs_row = new Adw.ActionRow ();
            docs_row.name = "settings-docs";
            docs_row.title = _("Help & documentation");
            docs_row.subtitle = Markup.escape_text (win.config.docs_url);
            docs_row.activatable = true;
            docs_row.add_suffix (new Gtk.Image.from_icon_name ("adw-external-link-symbolic"));
            docs_row.activated.connect (() => win.open_uri (win.config.docs_url));
            about.add (docs_row);
            var about_row = new Adw.ActionRow ();
            about_row.title = _("About %s").printf (win.config.name);
            about_row.activatable = true;
            about_row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
            about_row.activated.connect (() => { close (); win.navigate (Route.parse ("/about")); });
            about.add (about_row);
            general.add (about);
        }

        void update_storage () {
            int64 used = 0, pinned = 0;
            if (win.workspace.cache != null) {
                try { used = win.workspace.cache.total_bytes (); pinned = win.workspace.cache.pinned_bytes (); } catch (Error e) { }
            }
            var images = Images.get_default ().disk_bytes ();
            storage_row.subtitle = _("%s (saved for offline: %s; images: %s) of %s").printf (
                Format.size (used + images), Format.size (pinned), Format.size (images), Format.size (win.workspace.store.cache_limit_mb * 1024 * 1024));
        }

        void fill_sites () {
            sites_list.remove_all ();
            var store = win.workspace.store;
            for (int i = 0; i < store.sites.length; i++) {
                var s = store.sites[i];
                var row = new Adw.ActionRow ();
                row.title = Markup.escape_text (s.name);
                row.subtitle = Markup.escape_text (s.base_url);
                if (s.id == store.current_site) {
                    var cur = new Gtk.Image.from_icon_name ("object-select-symbolic");
                    cur.tooltip_text = _("Open now");
                    cur.update_property (Gtk.AccessibleProperty.LABEL, _("Open now"), -1);
                    row.add_prefix (cur);
                }
                var idx = i;
                if (i > 0 && !s.builtin && !store.sites[i - 1].builtin) {
                    var up = new Gtk.Button.from_icon_name ("go-up-symbolic");
                    up.add_css_class ("flat");
                    up.valign = Gtk.Align.CENTER;
                    up.tooltip_text = _("Move Up");
                    up.clicked.connect (() => {
                        var t = store.sites[idx - 1]; store.sites[idx - 1] = store.sites[idx]; store.sites[idx] = t;
                        store.save ();
                        fill_sites ();
                    });
                    row.add_suffix (up);
                }
                if (!s.builtin) {
                    var rm = new Gtk.Button.from_icon_name ("user-trash-symbolic");
                    rm.add_css_class ("flat");
                    rm.valign = Gtk.Align.CENTER;
                    rm.tooltip_text = _("Remove Site");
                    rm.update_property (Gtk.AccessibleProperty.LABEL, _("Remove site %s").printf (s.name), -1);
                    var ss = s;
                    rm.clicked.connect (() => remove_site (ss));
                    row.add_suffix (rm);
                }
                var open = s.id;
                row.activatable = true;
                row.activated.connect (() => { close (); win.workspace.open_site.begin (open); });
                sites_list.append (row);
            }
        }

        void remove_site (Site s) {
            var d = new Adw.AlertDialog (_("Remove %s?").printf (s.name),
                _("Its sign-in, bookmarks, drafts and offline content are removed from this device."));
            d.add_response ("cancel", _("_Cancel"));
            d.add_response ("remove", _("_Remove"));
            d.set_response_appearance ("remove", Adw.ResponseAppearance.DESTRUCTIVE);
            d.response.connect ((r) => {
                if (r != "remove") return;
                var store = win.workspace.store;
                store.sites.remove (s);
                store.forget_site (s.id);
                win.workspace.secrets.forget.begin (s.id);
                if (win.workspace.cache != null) { try { win.workspace.cache.forget_site (s.id); } catch (Error e) { } }
                var was_current = store.current_site == s.id;
                if (was_current) store.current_site = store.sites.length > 0 ? store.sites[0].id : null;
                store.save ();
                fill_sites ();
                if (was_current && store.current_site != null) win.workspace.open_site.begin (store.current_site);
            });
            d.present (this);
        }
    }

    public class ShortcutsDialog : Adw.Dialog {
        public ShortcutsDialog () {
            title = _("Keyboard Shortcuts");
            content_width = 460;
            var tv = new Adw.ToolbarView ();
            tv.add_top_bar (new Adw.HeaderBar ());
            var page = new Adw.PreferencesPage ();
            add_group (page, _("General"), {
                "<Control>f", _("Search"), "slash", _("Search"), "<Control>r", _("Refresh"),
                "Escape", _("Back"), "<Control>comma", _("Preferences"), "<Control>question", _("Keyboard Shortcuts"),
                "<Control>q", _("Quit")
            });
            add_group (page, _("Content"), { "<Control>d", _("Bookmark") });
            add_group (page, _("Editing"), {
                "<Control>s", _("Save Draft"), "<Control>Return", _("Publish"),
                "<Control>b", _("Bold"), "<Control>i", _("Italic"), "<Control>k", _("Link")
            });
            tv.content = page;
            child = tv;
        }

        void add_group (Adw.PreferencesPage page, string title, string[] pairs) {
            var g = new Adw.PreferencesGroup ();
            g.title = title;
            for (int i = 0; i + 1 < pairs.length; i += 2) {
                var r = new Adw.ActionRow ();
                r.title = pairs[i + 1];
                uint key;
                Gdk.ModifierType mods;
                Gtk.accelerator_parse (pairs[i], out key, out mods);
                var l = new Gtk.Label (Gtk.accelerator_get_label (key, mods));
                l.add_css_class ("dim-label");
                l.valign = Gtk.Align.CENTER;
                r.add_suffix (l);
                g.add (r);
            }
            page.add (g);
        }
    }
}
