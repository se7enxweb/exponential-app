// SPDX-License-Identifier: GPL-2.0-or-later
// Admin mode (spec 4): A1 Dashboard, A3 Notifications, A5 Cache, A6 System. Each screen shows only what the
// switched-on feature sets offer; a missing set gets an explanation naming the setting, never a broken screen.

namespace Exp {

    Gtk.Widget explain_set (string set, string what) {
        var st = new Adw.StatusPage ();
        st.icon_name = "dialog-information-symbolic";
        st.title = _("Not Switched On");
        st.description = _("%s needs the feature set “%s” of the site’s API. An administrator switches it on with:\n\n[ApiOperationSettings]\nEnabledSetList[]=%s").printf (what, set, set);
        return st;
    }

    Gtk.ScrolledWindow scrolled (Gtk.Widget w, int max = 900) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
        box.margin_top = 12; box.margin_bottom = 24; box.margin_start = 12; box.margin_end = 12;
        box.append (w);
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.child = Ui.clamp (box, max);
        return s;
    }

    /** A1: tiles of health, notifications, cache and publishing; refreshed every 60 s while shown. */
    public class DashboardPage : Page {
        Gtk.FlowBox tiles;
        uint timer = 0;

        public DashboardPage (Window win) {
            base (win, Destination.DASHBOARD.title (), "dashboard");
            var refresh = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
            refresh.tooltip_text = _("Refresh");
            refresh.action_name = "win.refresh";
            header.pack_end (refresh);
            tiles = new Gtk.FlowBox ();
            tiles.selection_mode = Gtk.SelectionMode.NONE;
            tiles.homogeneous = true;
            tiles.min_children_per_line = 1;
            tiles.max_children_per_line = 3;
            tiles.row_spacing = tiles.column_spacing = 12;
            set_body (scrolled (tiles, 1100));
            shown.connect (() => { if (timer == 0) timer = Timeout.add_seconds (60, () => { reload (); return Source.CONTINUE; }); });
            hidden.connect (() => { if (timer != 0) Source.remove (timer); timer = 0; });
        }

        Gtk.Widget tile (string icon, string heading, string value, string? detail, Destination? target, string? css = null) {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.margin_top = box.margin_bottom = 18;
            box.margin_start = box.margin_end = 18;
            var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            top.append (new Gtk.Image.from_icon_name (icon));
            top.append (Ui.label (heading, { "heading" }));
            box.append (top);
            var v = Ui.label (value, { "title-1" });
            if (css != null) v.add_css_class (css);
            box.append (v);
            if (detail != null) box.append (Ui.label (detail, { "caption", "dim-label" }));
            Gtk.Widget w;
            if (target != null) {
                var b = new Gtk.Button ();
                b.child = box;
                b.add_css_class ("card");
                b.add_css_class ("exp-card");
                var t = target;
                b.clicked.connect (() => win.select (t));
                b.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (heading, value), -1);
                w = b;
            } else {
                var f = new Gtk.Frame (null);
                f.child = box;
                f.add_css_class ("card");
                f.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (heading, value), -1);
                w = f;
            }
            return w;
        }

        public override void reload () {
            fill.begin (fresh_cancellable ());
        }

        async void fill (Cancellable c) {
            var caps = win.workspace.caps;
            var client = win.workspace.client;
            var list = new GenericArray<Gtk.Widget> ();
            if (caps.has_op ("health.status")) {
                try {
                    var h = (yield client.operation ("GET", "/health/status", null, c)).get_object ();
                    var ok = Ui.str (h, "status") == "ok";
                    int failed = 0;
                    if (h.has_member ("checks")) foreach (var e in h.get_array_member ("checks").get_elements ()) if (!e.get_object ().get_boolean_member_with_default ("ok", true)) failed++;
                    list.add (tile (ok ? "object-select-symbolic" : "dialog-warning-symbolic", _("System Health"),
                        ok ? _("Healthy") : _("Needs Attention"),
                        failed > 0 ? ngettext ("%d check failed", "%d checks failed", failed).printf (failed) : _("All checks passed"),
                        Destination.SYSTEM, ok ? "success" : "warning"));
                } catch (Error e) {
                    list.add (tile ("dialog-warning-symbolic", _("System Health"), "–", e.message, Destination.SYSTEM));
                }
            }
            if (caps.has_op ("notifications.unreadCount")) {
                yield win.workspace.poll_unread ();
                var n = win.workspace.unread;
                list.add (tile ("preferences-system-notifications-symbolic", _("Unread Notifications"), n.to_string (), null, Destination.NOTIFICATIONS));
            }
            if (caps.has_op ("analytics.publishing")) {
                try {
                    var now = new DateTime.now_utc ();
                    var from = now.add_days (-6).format ("%Y-%m-%d");
                    var a = yield client.operation ("GET", "/analytics/publishing?from=%s&to=%s".printf (from, now.format ("%Y-%m-%d")), null, c);
                    list.add (tile ("document-new-symbolic", _("Published This Week"), sum_counts (a).to_string (), null, null));
                } catch (Error e) {
                }
            }
            if (caps.has_op ("analytics.popular")) {
                try {
                    var a = yield client.operation ("GET", "/analytics/popular?limit=1", null, c);
                    var items = items_of (a);
                    if (items != null && items.get_length () > 0) {
                        var o = items.get_object_element (0);
                        list.add (tile ("starred-symbolic", _("Most Read"), Ui.str (o, "name", Ui.str (o, "title")), null, null));
                    }
                } catch (Error e) {
                }
            }
            if (caps.has_op ("cache.status")) {
                try {
                    var s = (yield client.operation ("GET", "/cache/status", null, c)).get_object ();
                    var http = s.has_member ("http") && s.get_member ("http").get_node_type () == Json.NodeType.OBJECT ? s.get_object_member ("http") : s;
                    var enabled = http.get_boolean_member_with_default ("enabled", false);
                    var hits = Ui.num (http, "hits");
                    var misses = Ui.num (http, "misses");
                    var ratio = hits + misses > 0 ? "%d %%".printf ((int) (100 * hits / (hits + misses))) : "–";
                    list.add (tile ("view-refresh-symbolic", _("HTTP Cache"), enabled ? ratio : _("Off"), enabled ? _("hit rate") : null, Destination.CACHE));
                } catch (Error e) {
                }
            }
            if (c.is_cancelled ()) return;
            tiles.remove_all ();
            foreach (var w in list.data) tiles.append (w);
            if (list.length == 0) show_status ("view-grid-symbolic", _("Nothing to Show"),
                _("The site offers none of the operations of the dashboard (health, notifications, analytics, cache)."));
            else stack.visible_child_name = "body";
        }

        static Json.Array? items_of (Json.Node n) {
            if (n.get_node_type () == Json.NodeType.ARRAY) return n.get_array ();
            if (n.get_node_type () == Json.NodeType.OBJECT) {
                var o = n.get_object ();
                foreach (var k in new string[] { "items", "days", "rows" })
                    if (o.has_member (k) && o.get_member (k).get_node_type () == Json.NodeType.ARRAY) return o.get_array_member (k);
            }
            return null;
        }

        static int64 sum_counts (Json.Node n) {
            if (n.get_node_type () == Json.NodeType.OBJECT && n.get_object ().has_member ("total")) return Ui.num (n.get_object (), "total");
            var items = items_of (n);
            int64 total = 0;
            if (items != null) foreach (var e in items.get_elements ()) {
                if (e.get_node_type () != Json.NodeType.OBJECT) continue;
                var o = e.get_object ();
                total += Ui.num (o, "count", Ui.num (o, "published"));
            }
            return total;
        }
    }

    /** A3: the user's notifications, unread first filter, mark read, mark all read, dismiss. */
    public class NotificationsPage : Page {
        Gtk.ListBox list;
        bool unread_only = false;

        public NotificationsPage (Window win) {
            base (win, Destination.NOTIFICATIONS.title (), "notifications");
            var filter = new Gtk.ToggleButton.with_mnemonic (_("_Unread"));
            filter.tooltip_text = _("Show unread only");
            filter.toggled.connect (() => { unread_only = filter.active; reload (); });
            header.pack_start (filter);
            var all = new Gtk.Button.with_mnemonic (_("Mark _All Read"));
            all.clicked.connect (() => mark_all.begin ());
            header.pack_end (all);
            list = new Gtk.ListBox ();
            list.add_css_class ("boxed-list");
            list.selection_mode = Gtk.SelectionMode.NONE;
        }

        public override void reload () {
            if (!win.workspace.caps.has_op ("notifications.list")) { set_body (explain_set ("notifications", _("Notifications"))); return; }
            show_loading ();
            load.begin (fresh_cancellable ());
        }

        async void load (Cancellable c) {
            try {
                var n = yield win.workspace.client.operation ("GET", "/notifications/notifications?limit=50" + (unread_only ? "&state=unread" : ""), null, c);
                list.remove_all ();
                var o = n.get_object ();
                var items = o.get_array_member ("items");
                if (items.get_length () == 0) {
                    show_status ("preferences-system-notifications-symbolic", _("No Notifications"), unread_only ? _("Everything is read.") : _("Notifications of the site appear here."));
                    return;
                }
                foreach (var e in items.get_elements ()) list.append (row (e.get_object ()));
                set_body (scrolled (list));
                win.workspace.unread = (int) Ui.num (o, "unread", win.workspace.unread);
            } catch (Error e) {
                show_error (e);
            }
        }

        Gtk.Widget row (Json.Object o) {
            var r = new Adw.ActionRow ();
            var read = o.get_boolean_member_with_default ("read", true);
            r.title = Markup.escape_text (Ui.str (o, "title", Ui.str (o, "label")));
            r.subtitle = Markup.escape_text ("%s · %s".printf (Ui.str (o, "text"), Format.date_time (Ui.str (o, "created"))));
            r.subtitle_lines = 3;
            if (!read) {
                var dot = new Gtk.Image.from_icon_name ("media-record-symbolic");
                dot.add_css_class ("accent");
                dot.update_property (Gtk.AccessibleProperty.LABEL, _("Unread"), -1);
                r.add_prefix (dot);
            }
            var id = Ui.num (o, "id");
            var url = Ui.str (o, "url");
            if (url != "") {
                r.activatable = true;
                r.activated.connect (() => {
                    mark.begin (id, true);
                    win.open_link (url.has_prefix ("/") ? win.workspace.client.base_url () + url : url);
                });
            }
            var toggle = new Gtk.Button.from_icon_name (read ? "mail-unread-symbolic" : "mail-read-symbolic");
            toggle.add_css_class ("flat");
            toggle.valign = Gtk.Align.CENTER;
            toggle.tooltip_text = read ? _("Mark as Unread") : _("Mark as Read");
            toggle.clicked.connect (() => mark.begin (id, !read));
            r.add_suffix (toggle);
            if (win.workspace.caps.has_op ("notifications.dismiss")) {
                var del = new Gtk.Button.from_icon_name ("user-trash-symbolic");
                del.add_css_class ("flat");
                del.valign = Gtk.Align.CENTER;
                del.tooltip_text = _("Dismiss");
                del.clicked.connect (() => dismiss.begin (id));
                r.add_suffix (del);
            }
            return r;
        }

        async void mark (int64 id, bool read) {
            try {
                var b = new Json.Builder ();
                b.begin_object ().set_member_name ("read").add_boolean_value (read).end_object ();
                yield win.workspace.client.operation ("POST", "/notifications/notifications/%lld/read".printf (id), b.get_root ());
                yield win.workspace.poll_unread ();
                reload ();
            } catch (Error e) {
                win.toast (e.message);
            }
        }

        async void dismiss (int64 id) {
            try {
                yield win.workspace.client.operation ("DELETE", "/notifications/notifications/%lld".printf (id));
                yield win.workspace.poll_unread ();
                reload ();
            } catch (Error e) {
                win.toast (e.message);
            }
        }

        async void mark_all () {
            try {
                yield win.workspace.client.operation ("POST", "/notifications/read-all");
                yield win.workspace.poll_unread ();
                reload ();
            } catch (Error e) {
                win.toast (e.message);
            }
        }
    }

    /** A5: cache status and purge (whole site, a subtree, tags), always confirmed with what is purged. */
    public class CachePage : Page {
        public CachePage (Window win) {
            base (win, Destination.CACHE.title (), "cache");
        }

        public override void reload () {
            if (!win.workspace.caps.has_op ("cache.status") && !win.workspace.caps.has_op ("cache.purge")) { set_body (explain_set ("cache", _("The cache screen"))); return; }
            show_loading ();
            load.begin (fresh_cancellable ());
        }

        async void load (Cancellable c) {
            var page = new Adw.PreferencesPage ();
            if (win.workspace.caps.has_op ("cache.status")) {
                try {
                    var s = (yield win.workspace.client.operation ("GET", "/cache/status", null, c)).get_object ();
                    foreach (var part in s.get_members ()) {
                        var v = s.get_member (part);
                        if (v.get_node_type () != Json.NodeType.OBJECT) continue;
                        var g = new Adw.PreferencesGroup ();
                        g.title = part == "http" ? _("HTTP Cache") : (part == "responses" || part == "response" ? _("API Response Cache") : part);
                        v.get_object ().foreach_member ((o, k, val) => {
                            if (val.get_node_type () != Json.NodeType.VALUE) return;
                            var r = new Adw.ActionRow ();
                            r.title = k;
                            var text = Ui.str (o, k);
                            if (val.get_value_type () == typeof (bool)) text = val.get_boolean () ? _("Yes") : _("No");
                            else if (k == "bytes") text = Format.size (val.get_int ());
                            r.subtitle = Markup.escape_text (text);
                            r.subtitle_selectable = true;
                            g.add (r);
                        });
                        page.add (g);
                    }
                } catch (Error e) {
                    show_error (e);
                    return;
                }
            }
            if (win.workspace.caps.has_op ("cache.purge")) {
                var g = new Adw.PreferencesGroup ();
                g.title = _("Purge");
                var all = new Adw.ActionRow ();
                all.title = _("Whole Site");
                all.subtitle = _("Every cached page and answer of the site");
                var all_btn = new Gtk.Button.with_label (_("Purge"));
                all_btn.add_css_class ("destructive-action");
                all_btn.valign = Gtk.Align.CENTER;
                all_btn.clicked.connect (() => confirm (_("Purge the whole cache of %s?").printf (win.workspace.site.name), null, true));
                all.add_suffix (all_btn);
                g.add (all);
                var sub = new Adw.ActionRow ();
                sub.title = _("One Subtree");
                sub.subtitle = _("A location and everything below it");
                var sub_btn = new Gtk.Button.with_label (_("Choose…"));
                sub_btn.valign = Gtk.Align.CENTER;
                sub_btn.clicked.connect (() => {
                    var p = new LocationPicker (win, _("Subtree"));
                    p.picked.connect ((id, name) => confirm (_("Purge the cache of “%s” and everything below it?").printf (name), { "p%lld".printf (id) }, false));
                    p.present (win);
                });
                sub.add_suffix (sub_btn);
                g.add (sub);
                var tags = new Adw.EntryRow ();
                tags.title = _("Cache Tags (separated by spaces)");
                tags.show_apply_button = true;
                tags.apply.connect (() => {
                    string[] t = {};
                    foreach (var w in tags.text.split (" ")) if (w.strip () != "") t += w.strip ();
                    if (t.length > 0) confirm (_("Purge the cache tags %s?").printf (string.joinv (", ", t)), t, false);
                });
                g.add (tags);
                page.add (g);
            }
            set_body (page);
        }

        void confirm (string question, string[]? tags, bool all) {
            var d = new Adw.AlertDialog (question, all
                ? _("The role-aware HTTP cache and the API’s response cache are emptied. Pages are built again on their next visit.")
                : _("Exactly the cached entries of these tags are purged: %s.").printf (string.joinv (", ", tags)));
            d.add_response ("cancel", _("_Cancel"));
            d.add_response ("purge", _("_Purge"));
            d.set_response_appearance ("purge", Adw.ResponseAppearance.DESTRUCTIVE);
            d.default_response = "cancel";
            d.response.connect ((r) => { if (r == "purge") purge.begin (tags, all); });
            d.present (win);
        }

        async void purge (string[]? tags, bool all) {
            var b = new Json.Builder ();
            b.begin_object ();
            if (all) b.set_member_name ("all").add_boolean_value (true);
            else {
                b.set_member_name ("tags").begin_array ();
                foreach (var t in tags) b.add_string_value (t);
                b.end_array ();
            }
            b.end_object ();
            try {
                yield win.workspace.client.operation ("POST", "/cache/purge", b.get_root ());
                win.toast (_("Cache purged."));
                reload ();
            } catch (Error e) {
                win.toast (e.message);
            }
        }
    }

    /** A6: health checks, versions, schema hash, feature sets, siteaccess and languages; copy a diagnostic summary. */
    public class SystemPage : Page {
        string summary = "";

        public SystemPage (Window win) {
            base (win, Destination.SYSTEM.title (), "system");
            var copy = new Gtk.Button.from_icon_name ("edit-copy-symbolic");
            copy.tooltip_text = _("Copy Diagnostic Summary");
            copy.update_property (Gtk.AccessibleProperty.LABEL, _("Copy Diagnostic Summary"), -1);
            copy.clicked.connect (() => {
                win.get_clipboard ().set_text (summary);
                win.toast (_("Diagnostic summary copied."));
            });
            header.pack_end (copy);
        }

        public override void reload () {
            show_loading ();
            load.begin (fresh_cancellable ());
        }

        Adw.ActionRow info (Adw.PreferencesGroup g, string title, string value, StringBuilder sb) {
            var r = new Adw.ActionRow ();
            r.title = title;
            r.subtitle = Markup.escape_text (value);
            r.subtitle_selectable = true;
            r.add_css_class ("property");
            g.add (r);
            sb.append ("%s: %s\n".printf (title, value));
            return r;
        }

        async void load (Cancellable c) {
            var caps = win.workspace.caps;
            var page = new Adw.PreferencesPage ();
            var sb = new StringBuilder ();
            sb.append ("%s %s (GNOME), %s\n".printf (win.config.name, VERSION, APP_ID));
            var g = new Adw.PreferencesGroup ();
            g.title = _("Site");
            info (g, _("Address"), win.workspace.site.base_url, sb);
            var v = caps.version;
            if (v != null) {
                info (g, _("Exponential"), v.kernel ?? "–", sb);
                info (g, _("API Version"), v.api != null ? v.api.to_string () : "–", sb);
                info (g, _("Schema Hash"), v.schema_hash ?? "–", sb);
                info (g, _("Schema of This App"), Exponential.SCHEMA_HASH, sb);
                info (g, _("Content Classes"), v.classes != null ? v.classes.to_string () : "–", sb);
            }
            info (g, _("Siteaccess"), caps.siteaccess ?? (v != null ? v.siteaccess ?? "–" : "–"), sb);
            info (g, _("Languages"), caps.languages.length > 0 ? string.joinv (", ", caps.languages) : "–", sb);
            info (g, _("GraphQL"), caps.graphql ? _("On") : _("Off or not reachable"), sb);
            string[] sets = {};
            caps.sets.foreach ((s) => sets += s);
            info (g, _("Feature Sets"), sets.length > 0 ? string.joinv (", ", sets) : _("None"), sb);
            page.add (g);
            if (caps.has_op ("health.status")) {
                try {
                    var h = (yield win.workspace.client.operation ("GET", "/health/status", null, c)).get_object ();
                    var hg = new Adw.PreferencesGroup ();
                    hg.title = _("Health");
                    hg.description = Ui.str (h, "status") == "ok" ? _("Healthy") : _("Needs attention");
                    sb.append ("health: %s\n".printf (Ui.str (h, "status")));
                    if (h.has_member ("checks")) foreach (var e in h.get_array_member ("checks").get_elements ()) {
                        var o = e.get_object ();
                        var ok = o.get_boolean_member_with_default ("ok", false);
                        var r = new Adw.ActionRow ();
                        r.title = Ui.str (o, "name");
                        var msg = Ui.str (o, "message");
                        r.subtitle = Markup.escape_text (ok ? (msg != "" ? msg : _("OK")) : (msg != "" ? msg : _("Failed")));
                        var icon = new Gtk.Image.from_icon_name (ok ? "object-select-symbolic" : "dialog-warning-symbolic");
                        icon.add_css_class (ok ? "success" : "warning");
                        icon.update_property (Gtk.AccessibleProperty.LABEL, ok ? _("OK") : _("Failed"), -1);
                        r.add_prefix (icon);
                        hg.add (r);
                        sb.append ("  %s: %s\n".printf (r.title, ok ? "ok" : "failed"));
                    }
                    foreach (var k in new string[] { "php", "kernel" }) if (h.has_member (k)) info (hg, k == "php" ? "PHP" : _("Kernel"), Ui.str (h, k), sb);
                    page.add (hg);
                } catch (Error e) {
                    var eg = new Adw.PreferencesGroup ();
                    eg.title = _("Health");
                    eg.description = e.message;
                    page.add (eg);
                }
            } else {
                var eg = new Adw.PreferencesGroup ();
                eg.title = _("Health");
                eg.description = _("The detailed health status needs the feature set “health” (EnabledSetList[]=health) and the policy setup/system_info.");
                page.add (eg);
            }
            if (c.is_cancelled ()) return;
            summary = sb.str;
            set_body (page);
        }
    }
}
