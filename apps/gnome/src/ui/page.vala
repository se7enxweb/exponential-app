// SPDX-License-Identifier: GPL-2.0-or-later
// The frame of every screen: a header bar, the body, and the states of spec 4 (loading, empty, error, offline,
// "Updated ..." stamp).

namespace Exp {

    public abstract class Page : Adw.NavigationPage {
        protected weak Window win;
        protected Adw.ToolbarView toolbar;
        protected Adw.HeaderBar header;
        protected Gtk.Stack stack;
        protected Adw.StatusPage status;
        protected Gtk.Label stamp;
        protected Cancellable? cancellable = null;
        Gtk.Box body_box;

        protected Page (Window win, string title, string tag) {
            Object (title: title, tag: tag);
            this.win = win;
            toolbar = new Adw.ToolbarView ();
            header = new Adw.HeaderBar ();
            toolbar.add_top_bar (header);
            stack = new Gtk.Stack ();
            stack.transition_type = Gtk.StackTransitionType.CROSSFADE;
            var spinner = new Gtk.Spinner ();
            spinner.spinning = true;
            spinner.set_size_request (32, 32);
            spinner.halign = spinner.valign = Gtk.Align.CENTER;
            spinner.update_property (Gtk.AccessibleProperty.LABEL, _("Loading"), -1);
            stack.add_named (spinner, "loading");
            status = new Adw.StatusPage ();
            stack.add_named (status, "status");
            body_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            stack.add_named (body_box, "body");
            stamp = Ui.label ("", { "dim-label", "caption", "exp-stamp" });
            stamp.visible = false;
            stamp.halign = Gtk.Align.CENTER;
            var outer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            stack.vexpand = true;
            outer.append (stack);
            outer.append (stamp);
            toolbar.content = outer;
            child = toolbar;
            hidden.connect (() => { if (cancellable != null) cancellable.cancel (); });
        }

        protected void set_body (Gtk.Widget w) {
            Gtk.Widget? c;
            while ((c = body_box.get_first_child ()) != null) body_box.remove (c);
            w.vexpand = true;
            body_box.append (w);
            stack.visible_child_name = "body";
        }

        protected void show_loading () {
            if (stack.visible_child_name != "body") stack.visible_child_name = "loading";
        }

        protected void show_status (string icon, string title, string? description, Gtk.Widget? action = null) {
            status.icon_name = icon;
            status.title = title;
            status.description = description;
            status.child = action;
            stack.visible_child_name = "status";
        }

        /** An error: the spec's wording, a retry button, the request id to copy for server errors. */
        protected void show_error (Error e) {
            if (e is IOError.CANCELLED) return;
            var kind = Failures.kind_of (e);
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.halign = Gtk.Align.CENTER;
            var retry = new Gtk.Button.with_mnemonic (_("_Try Again"));
            retry.add_css_class ("pill");
            retry.add_css_class ("suggested-action");
            retry.clicked.connect (() => reload ());
            box.append (retry);
            if (kind == FailureKind.UNAUTHORIZED) {
                var sign = new Gtk.Button.with_mnemonic (_("_Sign In"));
                sign.add_css_class ("pill");
                sign.clicked.connect (() => win.workspace.sign_in_start.begin (win));
                box.append (sign);
            }
            var rid = win.workspace.client != null ? win.workspace.client.last_request_id : null;
            if (kind == FailureKind.SERVER && rid != null) {
                var copy = new Gtk.Button.with_mnemonic (_("_Copy Request ID"));
                copy.add_css_class ("pill");
                copy.clicked.connect (() => {
                    win.get_clipboard ().set_text (rid);
                    win.toast (_("Request ID copied."));
                });
                box.append (copy);
            }
            string icon;
            switch (kind) {
            case FailureKind.NETWORK: icon = "network-offline-symbolic"; break;
            case FailureKind.FORBIDDEN: icon = "action-unavailable-symbolic"; break;
            case FailureKind.NOT_FOUND: icon = "edit-find-symbolic"; break;
            default: icon = "dialog-warning-symbolic"; break;
            }
            show_status (icon, kind == FailureKind.NETWORK ? _("Offline") : _("Something Went Wrong"), e.message, box);
        }

        protected void show_stamp (Answer a) {
            var age = get_real_time () / 1000000 - a.fetched_at;
            stamp.visible = a.from_cache && age > 300;
            stamp.label = Format.age (age);
        }

        /** Loads (or reloads) what the page shows. */
        public virtual void reload () {
        }

        protected Cancellable fresh_cancellable () {
            if (cancellable != null) cancellable.cancel ();
            cancellable = new Cancellable ();
            return cancellable;
        }
    }
}
