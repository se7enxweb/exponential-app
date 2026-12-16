// SPDX-License-Identifier: GPL-2.0-or-later
// Reader mode (spec 4): R1 Home, R2 Browse, R3 Content, R4 Search, R5 Saved, and the welcome page without a site.

namespace Exp {

    /** A row for a content of a list: thumbnail, name, class and date, chevron for containers. */
    Adw.ActionRow content_row (Window win, Json.Object o) {
        var row = new Adw.ActionRow ();
        var name = Ui.str (o, "name");
        row.title = Markup.escape_text (name);
        var cls = Ui.str (o, "className", Ui.str (o, "classIdentifier"));
        var date = Format.date (Ui.str (o, "modified", Ui.str (o, "published")));
        row.subtitle = Markup.escape_text (date != "" ? "%s · %s".printf (cls, date) : cls);
        row.title_lines = 2;
        row.activatable = true;
        var img = Ui.first_image (o);
        if (img != null && !win.workspace.store.data_saver) {
            var thumb = Ui.thumbnail (Ui.image_url (img, win.config.thumbnail_alias), 48, null);
            thumb.valign = Gtk.Align.CENTER;
            row.add_prefix (thumb);
        }
        int64 loc = 0;
        if (o.has_member ("location") && o.get_member ("location").get_node_type () == Json.NodeType.OBJECT) {
            var l = o.get_object_member ("location");
            loc = Ui.num (l, "id");
            if (win.workspace.signed_in () && (l.get_boolean_member_with_default ("hidden", false) || l.get_boolean_member_with_default ("invisible", false))) {
                var hidden = new Gtk.Label (_("Hidden"));
                hidden.add_css_class ("exp-tag");
                hidden.valign = Gtk.Align.CENTER;
                row.add_suffix (hidden);
            }
        }
        if (loc == 0) loc = Ui.num (o, "mainLocationId");
        var id = Ui.num (o, "id");
        var container = win.workspace.is_container (Ui.str (o, "classIdentifier"));
        row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        row.activated.connect (() => {
            if (container && loc > 0) win.open_browse (loc);
            else if (loc > 0) win.open_location (loc);
            else win.open_content (id);
        });
        return row;
    }

    public class WelcomePage : Page {
        public WelcomePage (Window win) {
            base (win, win.config.name, "welcome");
            var add = new Gtk.Button.with_mnemonic (_("_Add Site"));
            add.add_css_class ("pill");
            add.add_css_class ("suggested-action");
            add.halign = Gtk.Align.CENTER;
            add.action_name = "app.add-site";
            show_status (APP_ID, _("Welcome to %s").printf (win.config.name),
                _("Read, edit and run the content of any Exponential site. Add the address of a site to begin."),
                win.config.allow_user_sites ? add : null);
        }
    }

    /** R1: the site root, its hero image and its children as cards. */
    public class HomePage : Page {
        public HomePage (Window win) {
            base (win, Destination.HOME.title (), "home");
            var refresh = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
            refresh.tooltip_text = _("Refresh");
            refresh.action_name = "win.refresh";
            header.pack_end (refresh);
        }

        public override void reload () {
            var c = fresh_cancellable ();
            var client = win.workspace.client;
            if (client == null) return;
            var path = "/resolve?path=%2F";
            var cached = client.cached (path);
            if (cached != null) render.begin (cached, c); else show_loading ();
            load.begin (path, c);
        }

        async void load (string path, Cancellable c) {
            try {
                var a = yield win.workspace.client.fetch (path, c);
                yield render (a, c);
            } catch (Error e) {
                if (win.workspace.client.cached (path) == null) show_error (e);
            }
        }

        async void render (Answer a, Cancellable c) {
            var root = a.node.get_object ();
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
            box.margin_top = 24; box.margin_bottom = 24; box.margin_start = 18; box.margin_end = 18;
            var hero = Ui.first_image (root);
            if (hero != null && !win.workspace.store.data_saver) {
                var pic = new Gtk.Picture ();
                pic.content_fit = Gtk.ContentFit.COVER;
                pic.can_shrink = true;
                pic.height_request = 240;
                pic.add_css_class ("exp-hero");
                pic.overflow = Gtk.Overflow.HIDDEN;
                var alt = Ui.str (hero, "alt");
                if (alt != "") pic.alternative_text = alt; else pic.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                Images.get_default ().load (Ui.image_url (hero, win.config.image_alias), pic);
                box.append (pic);
            }
            var title = Ui.label (Ui.str (root, "name", win.workspace.site.name), { "title-1" });
            title.accessible_role = Gtk.AccessibleRole.HEADING;
            box.append (title);
            var flow = new Gtk.FlowBox ();
            flow.selection_mode = Gtk.SelectionMode.NONE;
            flow.homogeneous = true;
            flow.min_children_per_line = 1;
            flow.max_children_per_line = 4;
            flow.row_spacing = flow.column_spacing = 12;
            box.append (flow);
            set_body (scroll (box));
            show_stamp (a);
            win.set_offline (win.workspace.client.offline);
            int64 loc = 0;
            if (root.has_member ("location") && root.get_member ("location").get_node_type () == Json.NodeType.OBJECT)
                loc = Ui.num (root.get_object_member ("location"), "id");
            if (loc == 0) loc = Ui.num (root, "mainLocationId", win.workspace.caps.root_node_id);
            yield win.workspace.all_classes ();
            var path = "/locations/%lld/children?limit=24".printf (loc);
            var cached = win.workspace.client.cached (path);
            if (cached != null) fill (flow, cached);
            try {
                var children = yield win.workspace.client.fetch (path, c);
                fill (flow, children);
            } catch (Error e) {
                if (cached == null) flow.append (Ui.label (e.message, { "dim-label" }));
            }
        }

        Gtk.ScrolledWindow scroll (Gtk.Widget w) {
            var s = new Gtk.ScrolledWindow ();
            s.hscrollbar_policy = Gtk.PolicyType.NEVER;
            s.child = Ui.clamp (w, 1100);
            return s;
        }

        void fill (Gtk.FlowBox flow, Answer a) {
            flow.remove_all ();
            var items = a.node.get_object ().get_array_member ("items");
            if (items.get_length () == 0) {
                flow.append (Ui.label (_("Nothing published here yet."), { "dim-label" }));
                return;
            }
            foreach (var e in items.get_elements ()) flow.append (card (e.get_object ()));
        }

        Gtk.Widget card (Json.Object o) {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var img = Ui.first_image (o);
            if (img != null && !win.workspace.store.data_saver) {
                var pic = new Gtk.Picture ();
                pic.content_fit = Gtk.ContentFit.COVER;
                pic.can_shrink = true;
                pic.height_request = 140;
                pic.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                Images.get_default ().load (Ui.image_url (img, win.config.thumbnail_alias == "small" ? "medium" : win.config.thumbnail_alias), pic);
                box.append (pic);
            }
            var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            inner.margin_start = inner.margin_end = 12;
            inner.margin_bottom = 12;
            inner.margin_top = img != null ? 0 : 12;
            var name = Ui.label (Ui.str (o, "name"), { "heading" });
            name.lines = 3;
            name.ellipsize = Pango.EllipsizeMode.END;
            inner.append (name);
            var meta = Ui.str (o, "className", Ui.str (o, "classIdentifier"));
            var date = Format.date (Ui.str (o, "published"));
            inner.append (Ui.label (date != "" ? "%s · %s".printf (meta, date) : meta, { "caption", "dim-label" }));
            box.append (inner);
            var b = new Gtk.Button ();
            b.child = box;
            b.add_css_class ("card");
            b.add_css_class ("exp-card");
            b.overflow = Gtk.Overflow.HIDDEN;
            b.update_property (Gtk.AccessibleProperty.LABEL, Ui.str (o, "name"), -1);
            var id = Ui.num (o, "id");
            int64 loc = Ui.num (o, "mainLocationId");
            if (o.has_member ("location") && o.get_member ("location").get_node_type () == Json.NodeType.OBJECT) loc = Ui.num (o.get_object_member ("location"), "id");
            var container = win.workspace.is_container (Ui.str (o, "classIdentifier"));
            b.clicked.connect (() => {
                if (container && loc > 0) win.open_browse (loc); else if (loc > 0) win.open_location (loc); else win.open_content (id);
            });
            return b;
        }
    }

    /** R2: the children of a location, 25 at a time, with breadcrumb and sort. */
    public class BrowsePage : Page {
        int64 location_id;
        Gtk.ListBox list;
        Gtk.Box crumbs;
        int64 offset = 0;
        int64 total = -1;
        bool loading = false;
        string sort = "";
        Gtk.Box content;
        Gtk.ScrolledWindow scroller;

        public BrowsePage (Window win, int64 location_id) {
            base (win, Destination.BROWSE.title (), "browse-%lld".printf (location_id));
            this.location_id = location_id;
            var sort_model = new Gtk.StringList ({ _("Default Order"), _("Name"), _("Newest First") });
            var sort_dd = new Gtk.DropDown (sort_model, null);
            sort_dd.tooltip_text = _("Sort");
            sort_dd.update_property (Gtk.AccessibleProperty.LABEL, _("Sort"), -1);
            sort_dd.notify["selected"].connect (() => {
                sort = sort_dd.selected == 1 ? "&sort=name&order=asc" : (sort_dd.selected == 2 ? "&sort=published&order=desc" : "");
                reload ();
            });
            header.pack_end (sort_dd);
            content = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            content.margin_top = 12; content.margin_bottom = 24; content.margin_start = 12; content.margin_end = 12;
            crumbs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
            crumbs.update_property (Gtk.AccessibleProperty.LABEL, _("Breadcrumb"), -1);
            var crumb_scroll = new Gtk.ScrolledWindow ();
            crumb_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
            crumb_scroll.child = crumbs;
            content.append (crumb_scroll);
            list = new Gtk.ListBox ();
            list.add_css_class ("boxed-list");
            list.selection_mode = Gtk.SelectionMode.NONE;
            content.append (list);
            scroller = new Gtk.ScrolledWindow ();
            scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scroller.child = Ui.clamp (content, 900);
            scroller.edge_reached.connect ((pos) => { if (pos == Gtk.PositionType.BOTTOM) more.begin (); });
        }

        public override void reload () {
            var c = fresh_cancellable ();
            offset = 0;
            total = -1;
            list.remove_all ();
            show_loading ();
            first.begin (c);
        }

        async void first (Cancellable c) {
            var client = win.workspace.client;
            yield win.workspace.all_classes ();
            // the location itself (title, breadcrumb)
            try {
                var self_path = "/locations/%lld".printf (location_id);
                var a = client.cached (self_path) ?? yield client.fetch (self_path, c);
                var o = a.node.get_object ();
                title = Ui.str (o, "name", title);
                if (o.has_member ("location") && o.get_member ("location").get_node_type () == Json.NodeType.OBJECT)
                    breadcrumb.begin (Ui.str (o.get_object_member ("location"), "pathString"), c);
            } catch (Error e) {
                show_error (e);
                return;
            }
            yield page (c);
        }

        async void breadcrumb (string path_string, Cancellable c) {
            Gtk.Widget? w;
            while ((w = crumbs.get_first_child ()) != null) crumbs.remove (w);
            string[] ids = {};
            foreach (var p in path_string.split ("/")) if (p != "" && p != "1") ids += p;
            var root = win.workspace.caps.root_node_id;
            bool started = false;
            foreach (var sid in ids) {
                var id = int64.parse (sid);
                if (id == root) started = true;
                if (!started && id != root) continue;
                string name = sid;
                try {
                    var path = "/locations/%lld".printf (id);
                    var a = win.workspace.client.cached (path) ?? yield win.workspace.client.fetch (path, c);
                    name = Ui.str (a.node.get_object (), "name", sid);
                } catch (Error e) {
                }
                if (crumbs.get_first_child () != null) {
                    var sep = new Gtk.Image.from_icon_name ("go-next-symbolic");
                    sep.add_css_class ("dim-label");
                    sep.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                    crumbs.append (sep);
                }
                var b = new Gtk.Button.with_label (name);
                b.add_css_class ("flat");
                if (id == location_id) { b.sensitive = false; b.update_property (Gtk.AccessibleProperty.LABEL, _("Current: %s").printf (name), -1); }
                b.clicked.connect (() => win.open_browse (id));
                crumbs.append (b);
            }
        }

        async void page (Cancellable c) {
            if (loading) return;
            loading = true;
            var path = "/locations/%lld/children?limit=25&offset=%lld%s".printf (location_id, offset, sort);
            var cached = offset == 0 ? win.workspace.client.cached (path) : null;
            if (cached != null) append (cached);
            try {
                var a = yield win.workspace.client.fetch (path, c);
                if (cached != null) { list.remove_all (); offset = 0; }
                append (a);
                show_stamp (a);
            } catch (Error e) {
                if (cached == null && offset == 0) show_error (e);
                else win.toast (e.message);
            }
            win.set_offline (win.workspace.client.offline);
            loading = false;
        }

        void append (Answer a) {
            var o = a.node.get_object ();
            total = Ui.num (o, "total", 0);
            var items = o.get_array_member ("items");
            foreach (var e in items.get_elements ()) list.append (content_row (win, e.get_object ()));
            offset += items.get_length ();
            if (total == 0) {
                show_status ("folder-symbolic", _("Empty"), _("Nothing published here yet."));
                return;
            }
            set_body (scroller);
        }

        async void more () {
            if (total < 0 || offset >= total || loading) return;
            yield page (cancellable);
        }
    }

    /** R3: one content with its fields in class order. */
    public class ContentPage : Page {
        int64 location_id;
        int64 content_id;
        string? path = null;
        string? language = null;
        Json.Object? current = null;
        Gtk.ToggleButton bookmark_btn;
        Gtk.MenuButton more_btn;
        SimpleActionGroup actions;

        public ContentPage (Window win, int64 location_id, int64 content_id) {
            base (win, _("Content"), "content-%lld-%lld".printf (location_id, content_id));
            this.location_id = location_id;
            this.content_id = content_id;
            build_header ();
        }

        public ContentPage.for_path (Window win, string path, string? site_url) {
            base (win, _("Content"), "path-" + path);
            this.path = path;
            build_header ();
        }

        void build_header () {
            bookmark_btn = new Gtk.ToggleButton ();
            bookmark_btn.icon_name = "user-bookmarks-symbolic";
            bookmark_btn.tooltip_text = _("Bookmark");
            bookmark_btn.update_property (Gtk.AccessibleProperty.LABEL, _("Bookmark"), -1);
            bookmark_btn.visible = win.config.bookmarks;
            bookmark_btn.clicked.connect (toggle_bookmark);
            more_btn = new Gtk.MenuButton ();
            more_btn.icon_name = "view-more-symbolic";
            more_btn.tooltip_text = _("More");
            header.pack_end (more_btn);
            header.pack_end (bookmark_btn);
            actions = new SimpleActionGroup ();
            add_action ("share", () => share ());
            add_action ("open-browser", () => { var u = url (); if (u != null) win.open_uri (u); });
            add_action ("pin", () => pin.begin ());
            add_action ("edit", () => { if (current != null) win.edit (Ui.num (current, "id"), language); });
            add_action ("bookmark", () => { bookmark_btn.active = !bookmark_btn.active; toggle_bookmark (); });
            var lang = new SimpleAction ("language", VariantType.STRING);
            lang.activate.connect ((p) => { language = p.get_string (); reload (); });
            actions.add_action (lang);
            insert_action_group ("page", actions);
        }

        delegate void Act ();
        void add_action (string name, owned Act a) {
            var sa = new SimpleAction (name, null);
            sa.activate.connect (() => a ());
            actions.add_action (sa);
        }

        string request_path () {
            var lang = language != null ? "lang=" + Uri.escape_string (language, null, false) : "";
            if (path != null) return "/resolve?path=" + Uri.escape_string (path, null, false) + (lang != "" ? "&" + lang : "");
            if (location_id > 0) return "/locations/%lld%s".printf (location_id, lang != "" ? "?" + lang : "");
            return "/content/%lld%s".printf (content_id, lang != "" ? "?" + lang : "");
        }

        public override void reload () {
            var c = fresh_cancellable ();
            var p = request_path ();
            var cached = win.workspace.client.cached (p);
            if (cached != null) render.begin (cached); else show_loading ();
            load.begin (p, c);
        }

        async void load (string p, Cancellable c) {
            try {
                var a = yield win.workspace.client.fetch (p, c);
                yield render (a);
            } catch (Error e) {
                if (win.workspace.client.cached (p) == null) show_error (e);
                else win.toast (e.message);
            }
            win.set_offline (win.workspace.client.offline);
        }

        string? url () {
            return current != null && current.has_member ("url") && !current.get_member ("url").is_null () ? current.get_string_member ("url") : null;
        }

        async void render (Answer a) {
            var o = a.node.get_object ();
            current = o;
            title = Ui.str (o, "name", _("Content"));
            content_id = Ui.num (o, "id");
            var site = win.workspace.site;
            bookmark_btn.active = win.workspace.store.bookmark (site.id, content_id) != null;
            var cls_id = Ui.str (o, "classIdentifier");
            var cls = yield win.workspace.content_class (cls_id);
            update_menu (o);

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
            box.margin_top = 24; box.margin_bottom = 36; box.margin_start = 18; box.margin_end = 18;
            var h = Ui.label (title, { "title-1" });
            h.selectable = true;
            h.accessible_role = Gtk.AccessibleRole.HEADING;
            box.append (h);
            string[] meta = {};
            meta += Ui.str (o, "className", cls_id);
            var pub = Format.date (Ui.str (o, "published"));
            if (pub != "") meta += pub;
            if (o.has_member ("languages") && o.get_array_member ("languages").get_length () > 1)
                meta += ngettext ("%u language", "%u languages", o.get_array_member ("languages").get_length ()).printf (o.get_array_member ("languages").get_length ());
            box.append (Ui.label (string.joinv (" · ", meta), { "dim-label" }));

            var renderer = new FieldRenderer (win);
            var fields = o.has_member ("fields") && o.get_member ("fields").get_node_type () == Json.NodeType.OBJECT ? o.get_object_member ("fields") : new Json.Object ();
            var name_value = Ui.str (o, "name");
            if (cls != null && cls.fields != null) {
                foreach (var f in cls.fields.data) {
                    var v = fields.has_member (f.identifier) ? fields.get_member (f.identifier) : null;
                    var is_title = v != null && v.get_node_type () == Json.NodeType.VALUE && v.get_value_type () == typeof (string) && v.get_string () == name_value;
                    if (is_title) continue;
                    var w = renderer.field (f.name, f.datatype, v, false);
                    if (w != null) box.append (w);
                }
            } else {
                fields.foreach_member ((fo, k, v) => {
                    if (v.get_node_type () == Json.NodeType.VALUE && v.get_value_type () == typeof (string) && v.get_string () == name_value) return;
                    var w = renderer.field (k, null, v, false);
                    if (w != null) box.append (w);
                });
            }
            // children of a container (spec R3)
            if (cls != null && cls.container == true) {
                int64 loc = location_id;
                if (o.has_member ("location") && o.get_member ("location").get_node_type () == Json.NodeType.OBJECT) loc = Ui.num (o.get_object_member ("location"), "id");
                if (loc > 0) {
                    var children = new Gtk.ListBox ();
                    children.add_css_class ("boxed-list");
                    children.selection_mode = Gtk.SelectionMode.NONE;
                    var ch = Ui.label (_("Contents"), { "title-4" });
                    ch.accessible_role = Gtk.AccessibleRole.HEADING;
                    box.append (ch);
                    box.append (children);
                    fill_children.begin (children, loc);
                }
            }
            var s = new Gtk.ScrolledWindow ();
            s.hscrollbar_policy = Gtk.PolicyType.NEVER;
            s.child = Ui.clamp (box);
            set_body (s);
            show_stamp (a);
        }

        async void fill_children (Gtk.ListBox list, int64 loc) {
            var p = "/locations/%lld/children?limit=50".printf (loc);
            var a = win.workspace.client.cached (p);
            try { a = yield win.workspace.client.fetch (p, cancellable); } catch (Error e) { }
            if (a == null) return;
            foreach (var e in a.node.get_object ().get_array_member ("items").get_elements ()) list.append (content_row (win, e.get_object ()));
            if (list.get_first_child () == null) list.append (new Adw.ActionRow () { title = _("Nothing published here yet.") });
        }

        void update_menu (Json.Object o) {
            var m = new GLib.Menu ();
            var s1 = new GLib.Menu ();
            if (win.config.share) s1.append (_("_Copy Link"), "page.share");
            s1.append (_("Open in _Browser"), "page.open-browser");
            if (win.config.offline) s1.append (_("Save for _Offline"), "page.pin");
            m.append_section (null, s1);
            if (o.has_member ("languages") && o.get_array_member ("languages").get_length () > 1) {
                var langs = new GLib.Menu ();
                foreach (var l in o.get_array_member ("languages").get_elements ()) {
                    var item = new MenuItem (l.get_string (), null);
                    item.set_action_and_target_value ("page.language", new Variant.string (l.get_string ()));
                    langs.append_item (item);
                }
                m.append_submenu (_("_Language"), langs);
            }
            if (win.workspace.caps.editor_available (win.workspace.signed_in ()) && win.config.mode_editor) {
                var s2 = new GLib.Menu ();
                s2.append (_("_Edit"), "page.edit");
                m.append_section (null, s2);
            }
            more_btn.menu_model = m;
        }

        void toggle_bookmark () {
            if (current == null) return;
            var site = win.workspace.site;
            int64 loc = location_id;
            if (current.has_member ("location") && current.get_member ("location").get_node_type () == Json.NodeType.OBJECT) loc = Ui.num (current.get_object_member ("location"), "id");
            var on = win.workspace.store.toggle_bookmark (site.id, content_id, loc, Ui.str (current, "name"), Ui.str (current, "classIdentifier"));
            bookmark_btn.active = on;
            win.toast (on ? _("Bookmarked.") : _("Bookmark removed."));
        }

        /** The share link is the site's own public URL (spec 3.3). */
        void share () {
            var u = url ();
            if (u == null) { win.toast (_("This content has no public address.")); return; }
            win.get_clipboard ().set_text (u);
            win.toast (_("Link copied."));
        }

        /** Pin: the content, its images and its direct relations' summaries (spec 8). */
        async void pin () {
            var cache = win.workspace.cache;
            if (cache == null || current == null) return;
            var client = win.workspace.client;
            try {
                var key = Cache.key (client.site.id, "GET", request_path (), client.user_key ());
                yield client.fetch (request_path (), null);
                cache.pin (key, true);
                var img = Ui.first_image (current);
                if (img != null) Images.get_default ().load (Ui.image_url (img, win.config.image_alias), new Gtk.Picture ());
                if (win.workspace.is_container (Ui.str (current, "classIdentifier"))) {
                    int64 loc = location_id;
                    if (current.has_member ("location") && current.get_member ("location").get_node_type () == Json.NodeType.OBJECT) loc = Ui.num (current.get_object_member ("location"), "id");
                    var cp = "/locations/%lld/children?limit=50".printf (loc);
                    yield client.fetch (cp, null);
                    cache.pin (Cache.key (client.site.id, "GET", cp, client.user_key ()), true);
                }
                win.toast (_("Saved for offline reading."));
            } catch (Error e) {
                win.toast (e.message);
            }
        }
    }

    /** R4: search as you type (300 ms, at least 2 characters), class filters, recent searches, offline search. */
    public class SearchPage : Page {
        Gtk.SearchEntry entry;
        Gtk.ListBox results;
        Gtk.FlowBox filters;
        GenericSet<string> classes_on = new GenericSet<string> (str_hash, str_equal);
        uint debounce = 0;
        string? initial;
        Gtk.Box recent_box;
        Gtk.ScrolledWindow scroller;

        public SearchPage (Window win, string? query) {
            base (win, Destination.SEARCH.title (), "search");
            initial = query;
            entry = new Gtk.SearchEntry ();
            entry.placeholder_text = _("Search %s").printf (win.workspace.site != null ? win.workspace.site.name : "");
            entry.hexpand = true;
            entry.update_property (Gtk.AccessibleProperty.LABEL, _("Search"), -1);
            var clamp = new Adw.Clamp ();
            clamp.maximum_size = 560;
            clamp.child = entry;
            header.title_widget = clamp;
            entry.search_changed.connect (() => {
                if (debounce != 0) Source.remove (debounce);
                debounce = Timeout.add (300, () => { debounce = 0; run.begin (); return false; });
            });
            entry.activate.connect (() => { win.workspace.store.remember_search (entry.text); run.begin (); });

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.margin_top = 12; box.margin_bottom = 24; box.margin_start = 12; box.margin_end = 12;
            filters = new Gtk.FlowBox ();
            filters.selection_mode = Gtk.SelectionMode.NONE;
            filters.max_children_per_line = 30;
            filters.row_spacing = filters.column_spacing = 6;
            filters.update_property (Gtk.AccessibleProperty.LABEL, _("Filter by class"), -1);
            box.append (filters);
            recent_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.append (recent_box);
            results = new Gtk.ListBox ();
            results.add_css_class ("boxed-list");
            results.selection_mode = Gtk.SelectionMode.NONE;
            results.visible = false;
            box.append (results);
            scroller = new Gtk.ScrolledWindow ();
            scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scroller.child = Ui.clamp (box, 900);
            set_body (scroller);
            map.connect (() => entry.grab_focus ());
        }

        public override void reload () {
            if (initial != null) { entry.text = initial; initial = null; }
            build_filters.begin ();
            show_recent ();
            if (entry.text.length >= 2) run.begin ();
        }

        async void build_filters () {
            var classes = yield win.workspace.all_classes ();
            filters.remove_all ();
            foreach (var c in classes.data) {
                var t = new Gtk.ToggleButton.with_label (c.name ?? c.identifier);
                t.add_css_class ("pill");
                t.add_css_class ("exp-chip");
                var id = c.identifier;
                t.toggled.connect (() => {
                    if (t.active) classes_on.add (id); else classes_on.remove (id);
                    run.begin ();
                });
                filters.append (t);
            }
            filters.visible = classes.length > 0;
        }

        void show_recent () {
            Gtk.Widget? w;
            while ((w = recent_box.get_first_child ()) != null) recent_box.remove (w);
            var recent = win.workspace.store.recent_searches;
            recent_box.visible = recent.length > 0 && entry.text.length < 2;
            if (recent.length == 0) return;
            var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var h = Ui.label (_("Recent Searches"), { "heading" });
            h.hexpand = true;
            h.accessible_role = Gtk.AccessibleRole.HEADING;
            head.append (h);
            var clear = new Gtk.Button.with_mnemonic (_("C_lear"));
            clear.add_css_class ("flat");
            clear.clicked.connect (() => { win.workspace.store.clear_searches (); show_recent (); });
            head.append (clear);
            recent_box.append (head);
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            foreach (var q in recent) {
                var row = new Adw.ActionRow ();
                row.title = Markup.escape_text (q);
                row.activatable = true;
                row.add_prefix (new Gtk.Image.from_icon_name ("document-open-recent-symbolic"));
                row.activated.connect (() => { entry.text = q; });
                lb.append (row);
            }
            recent_box.append (lb);
        }

        async void run () {
            var q = entry.text.strip ();
            show_recent ();
            if (q.length < 2) { results.visible = false; return; }
            var c = fresh_cancellable ();
            var path = "/search?q=" + Uri.escape_string (q, null, false) + "&limit=30";
            if (classes_on.length > 0) {
                string[] cl = {};
                classes_on.foreach ((s) => cl += s);
                path += "&class=" + Uri.escape_string (string.joinv (",", cl), null, false);
            }
            try {
                var a = yield win.workspace.client.fetch (path, c);
                if (c.is_cancelled ()) return;
                show_results (a.node.get_object ().get_array_member ("items"), q, a.from_cache && win.workspace.client.offline);
            } catch (Error e) {
                if (c.is_cancelled ()) return;
                if (Failures.kind_of (e) == FailureKind.NETWORK && win.workspace.cache != null) {
                    // offline: the names and text of what is cached (spec 8)
                    try {
                        var found = win.workspace.cache.search (win.workspace.site.id, win.workspace.client.user_key (), q);
                        var arr = new Json.Array ();
                        var seen = new GenericSet<string> (str_hash, str_equal);
                        foreach (var body in found.data) {
                            var p = new Json.Parser ();
                            p.load_from_data (body);
                            var o = p.get_root ().get_object ();
                            var id = Ui.str (o, "id");
                            if (seen.contains (id)) continue;
                            seen.add (id);
                            arr.add_object_element (o);
                        }
                        show_results (arr, q, true);
                    } catch (Error e2) {
                        win.toast (e.message);
                    }
                } else {
                    win.toast (e.message);
                }
            }
        }

        void show_results (Json.Array items, string q, bool offline) {
            results.remove_all ();
            results.visible = true;
            if (offline) {
                var note = new Adw.ActionRow ();
                note.title = _("Offline – searching saved content only");
                note.add_prefix (new Gtk.Image.from_icon_name ("network-offline-symbolic"));
                results.append (note);
            }
            if (items.get_length () == 0) {
                var empty = new Adw.ActionRow ();
                empty.title = Markup.escape_text (_("No results for “%s”.").printf (q));
                results.append (empty);
                results.update_property (Gtk.AccessibleProperty.LABEL, _("No results"), -1);
                return;
            }
            foreach (var e in items.get_elements ()) results.append (content_row (win, e.get_object ()));
            results.update_property (Gtk.AccessibleProperty.LABEL,
                ngettext ("%u result", "%u results", items.get_length ()).printf (items.get_length ()), -1);
        }
    }

    /** R5: bookmarks (local) and offline items. */
    public class SavedPage : Page {
        Adw.ViewStack views;

        public SavedPage (Window win) {
            base (win, Destination.SAVED.title (), "saved");
            views = new Adw.ViewStack ();
            var sw = new Adw.ViewSwitcher ();
            sw.stack = views;
            sw.policy = Adw.ViewSwitcherPolicy.WIDE;
            header.title_widget = sw;
            set_body (views);
        }

        public override void reload () {
            var site = win.workspace.site;
            while (views.get_first_child () != null) views.remove (views.get_first_child ());
            if (win.config.bookmarks) {
                var lb = new Gtk.ListBox ();
                lb.add_css_class ("boxed-list");
                lb.selection_mode = Gtk.SelectionMode.NONE;
                int n = 0;
                foreach (var b in win.workspace.store.bookmarks.data) {
                    if (b.site_id != site.id) continue;
                    var row = new Adw.ActionRow ();
                    row.title = Markup.escape_text (b.name);
                    row.subtitle = b.class_identifier ?? "";
                    row.activatable = true;
                    var bb = b;
                    row.activated.connect (() => { if (bb.location_id > 0) win.open_location (bb.location_id); else win.open_content (bb.content_id); });
                    var rm = new Gtk.Button.from_icon_name ("user-trash-symbolic");
                    rm.valign = Gtk.Align.CENTER;
                    rm.add_css_class ("flat");
                    rm.tooltip_text = _("Remove Bookmark");
                    rm.update_property (Gtk.AccessibleProperty.LABEL, _("Remove bookmark %s").printf (b.name), -1);
                    rm.clicked.connect (() => {
                        win.workspace.store.toggle_bookmark (bb.site_id, bb.content_id, bb.location_id, bb.name, bb.class_identifier);
                        reload ();
                    });
                    row.add_suffix (rm);
                    lb.append (row);
                    n++;
                }
                Gtk.Widget page;
                if (n == 0) {
                    var st = new Adw.StatusPage ();
                    st.icon_name = "user-bookmarks-symbolic";
                    st.title = _("No Bookmarks");
                    st.description = _("Bookmark content to find it here again.");
                    page = st;
                } else page = wrap (lb);
                views.add_titled_with_icon (page, "bookmarks", _("Bookmarks"), "user-bookmarks-symbolic");
            }
            if (win.config.offline && win.workspace.cache != null) {
                var lb = new Gtk.ListBox ();
                lb.add_css_class ("boxed-list");
                lb.selection_mode = Gtk.SelectionMode.NONE;
                int n = 0;
                try {
                    foreach (var e in win.workspace.cache.pinned (site.id).data) {
                        if (e.name == null) continue;
                        var row = new Adw.ActionRow ();
                        row.title = Markup.escape_text (e.name);
                        row.subtitle = "%s · %s".printf (Format.size (e.body.length), Format.age (e.age ()));
                        row.activatable = true;
                        var p = new Json.Parser ();
                        p.load_from_data (e.body);
                        var o = p.get_root ().get_object ();
                        var id = Ui.num (o, "id");
                        row.activated.connect (() => win.open_content (id));
                        var rm = new Gtk.Button.with_label (_("Remove"));
                        rm.valign = Gtk.Align.CENTER;
                        var key = e.key;
                        rm.clicked.connect (() => {
                            try { win.workspace.cache.pin (key, false); } catch (Error err) { }
                            reload ();
                        });
                        row.add_suffix (rm);
                        lb.append (row);
                        n++;
                    }
                } catch (Error e) {
                }
                Gtk.Widget page;
                if (n == 0) {
                    var st = new Adw.StatusPage ();
                    st.icon_name = "folder-download-symbolic";
                    st.title = _("Nothing Saved for Offline");
                    st.description = _("Use “Save for Offline” on a content to read it without a connection.");
                    page = st;
                } else {
                    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
                    var refresh = new Gtk.Button.with_mnemonic (_("_Refresh All"));
                    refresh.halign = Gtk.Align.END;
                    refresh.clicked.connect (() => refresh_all.begin ());
                    box.append (refresh);
                    box.append (lb);
                    page = wrap (box);
                }
                views.add_titled_with_icon (page, "offline", _("Offline"), "folder-download-symbolic");
            }
        }

        async void refresh_all () {
            var client = win.workspace.client;
            int n = 0;
            try {
                foreach (var e in win.workspace.cache.pinned (client.site.id).data) {
                    // key: "<site> GET <path> <user>"
                    var parts = e.key.split (" ");
                    if (parts.length < 4) continue;
                    try { yield client.fetch (parts[2], null); n++; } catch (Error err) { }
                }
            } catch (Error e) {
            }
            win.toast (ngettext ("%d item refreshed.", "%d items refreshed.", n).printf (n));
            reload ();
        }

        Gtk.Widget wrap (Gtk.Widget w) {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            box.margin_top = 12; box.margin_bottom = 24; box.margin_start = 12; box.margin_end = 12;
            box.append (w);
            var s = new Gtk.ScrolledWindow ();
            s.hscrollbar_policy = Gtk.PolicyType.NEVER;
            s.child = Ui.clamp (box, 900);
            return s;
        }
    }
}
