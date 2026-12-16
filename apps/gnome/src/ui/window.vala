// SPDX-License-Identifier: GPL-2.0-or-later
// The main window: a sidebar with the site switcher and the destinations of the modes the user has (spec 2, 3),
// and the content as a navigation view. Below 600 px the split view collapses into one pane.

namespace Exp {

    public enum Destination {
        HOME, BROWSE, SEARCH, SAVED, DRAFTS, CREATE, MEDIA, DASHBOARD, NOTIFICATIONS, CACHE, SYSTEM;

        public string title () {
            switch (this) {
            case HOME: return _("Home");
            case BROWSE: return _("Browse");
            case SEARCH: return _("Search");
            case SAVED: return _("Saved");
            case DRAFTS: return _("My Drafts");
            case CREATE: return _("Create");
            case MEDIA: return _("Media");
            case DASHBOARD: return _("Dashboard");
            case NOTIFICATIONS: return _("Notifications");
            case CACHE: return _("Cache");
            case SYSTEM: return _("System");
            default: return "";
            }
        }

        public string icon () {
            switch (this) {
            case HOME: return "go-home-symbolic";
            case BROWSE: return "folder-symbolic";
            case SEARCH: return "system-search-symbolic";
            case SAVED: return "user-bookmarks-symbolic";
            case DRAFTS: return "document-edit-symbolic";
            case CREATE: return "list-add-symbolic";
            case MEDIA: return "image-x-generic-symbolic";
            case DASHBOARD: return "view-grid-symbolic";
            case NOTIFICATIONS: return "preferences-system-notifications-symbolic";
            case CACHE: return "view-refresh-symbolic";
            case SYSTEM: return "computer-symbolic";
            default: return "";
            }
        }

        public string mode () {
            if (this <= SAVED) return "reader";
            if (this <= MEDIA) return "editor";
            return "admin";
        }
    }

    public class Window : Adw.ApplicationWindow {
        public Workspace workspace { get; construct; }
        public AppConfig config { get { return workspace.config; } }

        Adw.ToastOverlay toasts;
        Adw.NavigationSplitView split;
        public Adw.NavigationView nav;
        Adw.Banner banner;
        Gtk.ListBox sidebar;
        Gtk.MenuButton site_button;
        Gtk.Label site_label;
        Adw.Avatar site_avatar;
        Gtk.Box account_box;
        Adw.NavigationPage content_page;
        Destination current = Destination.HOME;
        HashTable<Gtk.ListBoxRow, Destination?> rows = new HashTable<Gtk.ListBoxRow, Destination?> (direct_hash, direct_equal);
        Gtk.Label? notification_badge = null;
        bool selecting = false;
        /** A deep link that arrived before the site answered: applied once the capabilities are known. */
        Route? pending_route = null;
        bool ready = false;

        public Window (Application app, Workspace workspace) {
            Object (application: app, workspace: workspace, default_width: 1180, default_height: 780,
                    width_request: 360, height_request: 294, title: workspace.config.name);
            if (APP_ID.has_suffix ("Devel")) add_css_class ("devel");
            build ();
            workspace.toast.connect ((m) => toast (m));
            workspace.site_changed.connect (() => { ready = false; update_site (); show_destination (Destination.HOME); });
            workspace.capabilities_changed.connect (() => {
                rebuild_sidebar ();
                update_account ();
                ready = true;
                if (pending_route != null) {
                    var r = pending_route;
                    pending_route = null;
                    navigate (r);
                }
            });
            workspace.notify["unread"].connect (update_badge);
            workspace.store.changed.connect (update_site_menu);
        }

        void build () {
            toasts = new Adw.ToastOverlay ();
            split = new Adw.NavigationSplitView ();
            split.min_sidebar_width = 220;
            split.max_sidebar_width = 300;

            // ---- sidebar ----
            var side_tv = new Adw.ToolbarView ();
            var side_header = new Adw.HeaderBar ();
            site_avatar = new Adw.Avatar (24, null, true);
            site_label = new Gtk.Label ("");
            site_label.ellipsize = Pango.EllipsizeMode.END;
            site_label.add_css_class ("heading");
            var site_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            site_box.append (site_avatar);
            site_box.append (site_label);
            site_button = new Gtk.MenuButton ();
            site_button.child = site_box;
            site_button.add_css_class ("flat");
            site_button.tooltip_text = _("Switch Site");
            site_button.update_property (Gtk.AccessibleProperty.LABEL, _("Switch Site"), -1);
            side_header.title_widget = site_button;
            var menu = new GLib.Menu ();
            var sec = new GLib.Menu ();
            sec.append (_("_Preferences"), "app.preferences");
            sec.append (_("_Keyboard Shortcuts"), "win.show-help-overlay");
            sec.append (_("_Documentation"), "app.documentation");
            sec.append (_("_About %s").printf (config.name), "app.about");
            menu.append_section (null, sec);
            var menu_button = new Gtk.MenuButton ();
            menu_button.icon_name = "open-menu-symbolic";
            menu_button.menu_model = menu;
            menu_button.primary = true;
            menu_button.tooltip_text = _("Main Menu");
            side_header.pack_end (menu_button);
            side_tv.add_top_bar (side_header);

            sidebar = new Gtk.ListBox ();
            sidebar.add_css_class ("navigation-sidebar");
            sidebar.selection_mode = Gtk.SelectionMode.SINGLE;
            sidebar.update_property (Gtk.AccessibleProperty.LABEL, _("Destinations"), -1);
            sidebar.row_selected.connect ((row) => {
                if (row == null || selecting) return;
                var d = rows.lookup (row);
                if (d != null) show_destination (d);
                split.show_content = true;
            });
            sidebar.set_header_func ((row, before) => {
                var d = rows.lookup (row);
                var b = before != null ? rows.lookup (before) : null;
                if (d == null || (b != null && b.mode () == d.mode())) { row.set_header (null); return; }
                string title = d.mode () == "reader" ? _("Read") : (d.mode () == "editor" ? _("Edit") : _("Administer"));
                var l = Ui.label (title, { "heading", "dim-label", "exp-sidebar-heading" });
                l.accessible_role = Gtk.AccessibleRole.HEADING;
                row.set_header (l);
            });
            var side_scroll = new Gtk.ScrolledWindow ();
            side_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
            side_scroll.child = sidebar;
            side_tv.content = side_scroll;
            account_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            account_box.add_css_class ("exp-account");
            side_tv.add_bottom_bar (account_box);
            var sidebar_page = new Adw.NavigationPage (side_tv, config.name);
            split.sidebar = sidebar_page;

            // ---- content ----
            nav = new Adw.NavigationView ();
            banner = new Adw.Banner (_("Offline – showing saved content"));
            banner.button_label = _("_Retry");
            banner.button_clicked.connect (() => {
                workspace.discover.begin ();
                var p = nav.visible_page as Page;
                if (p != null) p.reload ();
            });
            var content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            content_box.append (banner);
            nav.vexpand = true;
            content_box.append (nav);
            content_page = new Adw.NavigationPage (content_box, config.name);
            split.content = content_page;
            nav.notify["visible-page"].connect (() => {
                if (nav.visible_page != null) content_page.title = nav.visible_page.title;
            });

            toasts.child = split;
            content = toasts;

            var bp = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("max-width: 600sp"));
            bp.add_setter (split, "collapsed", true);
            add_breakpoint (bp);

            install_shortcuts ();
            rebuild_sidebar ();
            update_site ();
            update_account ();
        }

        void install_shortcuts () {
            var back = new SimpleAction ("back", null);
            back.activate.connect (() => {
                if (nav.navigation_stack.get_n_items () > 1) nav.pop ();
                else if (split.collapsed) split.show_content = false;
            });
            add_action (back);
            var search = new SimpleAction ("search", null);
            search.activate.connect (() => select (Destination.SEARCH));
            add_action (search);
            var refresh = new SimpleAction ("refresh", null);
            refresh.activate.connect (() => {
                var p = nav.visible_page as Page;
                if (p != null) p.reload ();
            });
            add_action (refresh);
            var help = new SimpleAction ("show-help-overlay", null);
            help.activate.connect (() => new ShortcutsDialog ().present (this));
            add_action (help);
            var app = (Gtk.Application) GLib.Application.get_default ();
            app.set_accels_for_action ("win.back", { "Escape", "<Alt>Left" });
            app.set_accels_for_action ("win.search", { "<Control>f", "slash" });
            app.set_accels_for_action ("win.refresh", { "<Control>r", "F5" });
            app.set_accels_for_action ("win.show-help-overlay", { "<Control>question" });
            app.set_accels_for_action ("app.preferences", { "<Control>comma" });
            app.set_accels_for_action ("app.documentation", { "F1" });
            app.set_accels_for_action ("app.quit", { "<Control>q" });
            app.set_accels_for_action ("page.save", { "<Control>s" });
            app.set_accels_for_action ("page.publish", { "<Control>Return" });
            app.set_accels_for_action ("page.bookmark", { "<Control>d" });
            // "/" must not steal the slash from text fields: a key controller in capture phase only for non-editables
            var keys = new Gtk.EventControllerKey ();
            keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            keys.key_pressed.connect ((keyval, code, state) => {
                if (keyval == Gdk.Key.slash && (state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)) == 0) {
                    var f = get_focus ();
                    if (f is Gtk.Editable || f is Gtk.Text || f is Gtk.TextView) return false;
                    select (Destination.SEARCH);
                    return true;
                }
                if (keyval == Gdk.Key.Escape) {
                    var f = get_focus ();
                    if (f is Gtk.Text || f is Gtk.TextView) return false;
                }
                return false;
            });
            ((Gtk.Widget) this).add_controller (keys);
        }

        public void toast (string message) {
            var t = new Adw.Toast (message);
            t.timeout = 4;
            toasts.add_toast (t);
        }

        bool mode_on (string mode) {
            switch (mode) {
            case "reader": return config.mode_reader;
            case "editor": return config.mode_editor && workspace.caps.editor_available (workspace.signed_in ());
            case "admin": return config.mode_admin && workspace.caps.admin_available (workspace.signed_in ());
            default: return false;
            }
        }

        bool destination_on (Destination d) {
            if (!mode_on (d.mode ())) return false;
            var c = workspace.caps;
            switch (d) {
            case Destination.SAVED: return config.bookmarks || config.offline;
            case Destination.MEDIA: return c.graphql;
            case Destination.DASHBOARD:
                return c.has_op ("health.status") || c.has_op ("notifications.unreadCount") || c.has_op ("cache.status") || c.has_op ("analytics.publishing");
            case Destination.NOTIFICATIONS: return c.has_op ("notifications.list");
            case Destination.CACHE: return c.has_op ("cache.status") || c.has_op ("cache.purge");
            case Destination.SYSTEM: return true;
            default: return true;
            }
        }

        void rebuild_sidebar () {
            selecting = true;
            Gtk.Widget? c;
            while ((c = sidebar.get_first_child ()) != null) sidebar.remove (c);
            rows.remove_all ();
            notification_badge = null;
            Gtk.ListBoxRow? selected = null;
            for (int i = Destination.HOME; i <= Destination.SYSTEM; i++) {
                var d = (Destination) i;
                if (!destination_on (d)) continue;
                var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                box.append (new Gtk.Image.from_icon_name (d.icon ()));
                var l = new Gtk.Label (d.title ());
                l.xalign = 0;
                l.hexpand = true;
                box.append (l);
                if (d == Destination.NOTIFICATIONS) {
                    notification_badge = new Gtk.Label ("");
                    notification_badge.add_css_class ("exp-badge");
                    notification_badge.visible = false;
                    box.append (notification_badge);
                }
                var row = new Gtk.ListBoxRow ();
                row.child = box;
                row.update_property (Gtk.AccessibleProperty.LABEL, d.title (), -1);
                sidebar.append (row);
                rows.insert (row, d);
                if (d == current) selected = row;
            }
            if (selected != null) sidebar.select_row (selected);
            selecting = false;
            update_badge ();
            if (selected == null && !destination_on (current)) select (Destination.HOME);
            else if (workspace.site != null && workspace.site.id != null) workspace.store.last_mode.insert (workspace.site.id, current.mode ());
        }

        void update_badge () {
            if (notification_badge == null) return;
            var n = workspace.unread;
            notification_badge.visible = n > 0;
            notification_badge.label = n > 99 ? "99+" : n.to_string ();
            notification_badge.update_property (Gtk.AccessibleProperty.LABEL,
                ngettext ("%d unread notification", "%d unread notifications", n).printf (n), -1);
        }

        public void select (Destination d) {
            var it = rows.get_keys ();
            foreach (var row in it) {
                if (rows.lookup (row) == d) {
                    sidebar.select_row (row);
                    show_destination (d);
                    split.show_content = true;
                    return;
                }
            }
            show_destination (d);
        }

        void show_destination (Destination d) {
            current = d;
            if (workspace.site == null) {
                nav.replace ({ new WelcomePage (this) });
                return;
            }
            Page page;
            switch (d) {
            case Destination.BROWSE: page = new BrowsePage (this, workspace.caps.root_node_id); break;
            case Destination.SEARCH: page = new SearchPage (this, null); break;
            case Destination.SAVED: page = new SavedPage (this); break;
            case Destination.DRAFTS: page = new DraftsPage (this); break;
            case Destination.CREATE: page = new CreatePage (this, 0); break;
            case Destination.MEDIA: page = new MediaPage (this); break;
            case Destination.DASHBOARD: page = new DashboardPage (this); break;
            case Destination.NOTIFICATIONS: page = new NotificationsPage (this); break;
            case Destination.CACHE: page = new CachePage (this); break;
            case Destination.SYSTEM: page = new SystemPage (this); break;
            default: page = new HomePage (this); break;
            }
            nav.replace ({ page });
            page.reload ();
            if (workspace.site != null) {
                workspace.store.last_mode.insert (workspace.site.id, d.mode ());
            }
        }

        public void push (Page p) {
            nav.push (p);
            p.reload ();
            split.show_content = true;
        }

        public void open_location (int64 id) { push (new ContentPage (this, id, 0)); }
        public void open_content (int64 id) { push (new ContentPage (this, 0, id)); }
        public void open_browse (int64 id) { push (new BrowsePage (this, id)); }

        public void open_uri (string url) {
            var launcher = new Gtk.UriLauncher (url);
            launcher.launch.begin (this, null);
        }

        /** A link of the site's rich text: same site opens in the app, others in the browser (spec 10). */
        public void open_link (string href) {
            var base_url = workspace.client != null ? workspace.client.base_url () : "";
            if (base_url != "" && (href.has_prefix (base_url + "/") || href.has_prefix ("/"))) {
                var path = href.has_prefix ("/") ? href : href.substring (base_url.length);
                push (new ContentPage.for_path (this, path, href.has_prefix ("/") ? base_url + href : href));
                return;
            }
            open_uri (href);
        }

        public void edit (int64 content_id, string? language) {
            push (new EditPage.existing (this, content_id, language));
        }

        public void set_offline (bool offline) {
            banner.revealed = offline;
        }

        void update_site () {
            var s = workspace.site;
            site_label.label = s != null ? s.name : config.name;
            site_avatar.text = s != null ? s.name : config.name;
            title = s != null ? "%s – %s".printf (s.name, config.name) : config.name;
            update_site_menu ();
            if (workspace.client != null) {
                workspace.client.notify["offline"].connect (() => set_offline (workspace.client.offline));
            }
        }

        void update_site_menu () {
            var m = new GLib.Menu ();
            var list = new GLib.Menu ();
            foreach (var s in workspace.store.sites.data) {
                var item = new MenuItem (s.name, null);
                item.set_action_and_target_value ("app.switch-site", new Variant.string (s.id));
                list.append_item (item);
            }
            m.append_section (null, list);
            var manage = new GLib.Menu ();
            if (config.allow_user_sites) manage.append (_("_Add Site…"), "app.add-site");
            manage.append (_("_Manage Sites…"), "app.manage-sites");
            m.append_section (null, manage);
            site_button.menu_model = m;
        }

        void update_account () {
            Gtk.Widget? c;
            while ((c = account_box.get_first_child ()) != null) account_box.remove (c);
            if (workspace.site == null) return;
            if (workspace.signed_in ()) {
                var name = workspace.caps.user_name ?? workspace.caps.login ?? _("Signed in");
                var row = new Adw.ActionRow ();
                row.title = name;
                row.subtitle = workspace.client.session.api_key ? _("Personal API key") : workspace.site.host ();
                var av = new Adw.Avatar (32, name, true);
                row.add_prefix (av);
                var out_btn = new Gtk.Button.from_icon_name ("system-log-out-symbolic");
                out_btn.tooltip_text = _("Sign Out");
                out_btn.valign = Gtk.Align.CENTER;
                out_btn.add_css_class ("flat");
                out_btn.update_property (Gtk.AccessibleProperty.LABEL, _("Sign Out"), -1);
                out_btn.clicked.connect (() => confirm_sign_out ());
                row.add_suffix (out_btn);
                var lb = new Gtk.ListBox ();
                lb.add_css_class ("navigation-sidebar");
                lb.selection_mode = Gtk.SelectionMode.NONE;
                lb.append (row);
                account_box.append (lb);
            } else if (config.mode_editor || config.mode_admin) {
                var b = new Gtk.Button.with_mnemonic (_("_Sign In"));
                b.add_css_class ("pill");
                b.margin_start = b.margin_end = 12;
                b.margin_top = b.margin_bottom = 12;
                b.tooltip_text = _("Sign in to edit and administer this site");
                b.clicked.connect (() => workspace.sign_in_start.begin (this));
                account_box.append (b);
            }
        }

        void confirm_sign_out () {
            var d = new Adw.AlertDialog (_("Sign Out?"),
                _("Your sign-in and the content saved with it for %s are removed from this device. Reading stays possible.").printf (workspace.site.name));
            d.add_response ("cancel", _("_Cancel"));
            d.add_response ("out", _("_Sign Out"));
            d.set_response_appearance ("out", Adw.ResponseAppearance.DESTRUCTIVE);
            d.default_response = "cancel";
            d.response.connect ((r) => { if (r == "out") workspace.sign_out.begin (); });
            d.present (this);
        }

        /** A deep link or route (spec 3.3). */
        public void navigate (Route r) {
            if (!ready && r.kind != RouteKind.SITE && r.kind != RouteKind.ABOUT && r.kind != RouteKind.SETTINGS) {
                pending_route = r;
                return;
            }
            switch (r.kind) {
            case RouteKind.HOME: select (Destination.HOME); break;
            case RouteKind.SITE:
                if (workspace.store.site (r.text) != null) workspace.open_site.begin (r.text);
                break;
            case RouteKind.BROWSE: select (Destination.BROWSE); open_browse (r.id); break;
            case RouteKind.CONTENT: open_content (r.id); break;
            case RouteKind.LOCATION: open_location (r.id); break;
            case RouteKind.PATH: push (new ContentPage.for_path (this, r.text, null)); break;
            case RouteKind.SEARCH:
                current = Destination.SEARCH;
                var sp = new SearchPage (this, r.text);
                nav.replace ({ sp });
                sp.reload ();
                break;
            case RouteKind.SAVED: select (Destination.SAVED); break;
            case RouteKind.DRAFTS: select (Destination.DRAFTS); break;
            case RouteKind.EDIT_NEW: push (new CreatePage (this, r.id, r.text)); break;
            case RouteKind.EDIT: push (new EditPage.existing (this, r.id, r.text)); break;
            case RouteKind.ADMIN: select (Destination.DASHBOARD); break;
            case RouteKind.ADMIN_NOTIFICATIONS: select (Destination.NOTIFICATIONS); break;
            case RouteKind.ADMIN_CACHE: select (Destination.CACHE); break;
            case RouteKind.ADMIN_SYSTEM: select (Destination.SYSTEM); break;
            case RouteKind.SETTINGS: activate_action ("app.preferences", null); break;
            case RouteKind.ABOUT: push (new AboutPage (this)); break;
            case RouteKind.VERSIONS:
            case RouteKind.ADMIN_APPROVALS:
            case RouteKind.ADMIN_USERS:
                toast (_("This screen is not available in this version of the app."));
                break;
            default:
                toast (_("The link could not be opened."));
                break;
            }
        }
    }
}
