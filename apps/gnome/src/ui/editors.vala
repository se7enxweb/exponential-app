// SPDX-License-Identifier: GPL-2.0-or-later
// Field editors per datatype (spec 9): each one gives its value in the string format the kernel reads, and shows
// the message of a check (local or the server's BAD_USER_INPUT) at the field.

namespace Exp {

    public abstract class FieldEditor : Object {
        public string identifier;
        public string name;
        public string datatype;
        public bool required;
        public string? description;
        public signal void changed ();
        protected Gtk.Label error_label;

        public abstract Gtk.Widget widget ();
        /** The value in the datatype's string format (FieldValue). */
        public abstract string value ();
        public abstract void set_value (string? v);
        /** A file to upload with the value (image, file); null for others. */
        public virtual File? upload () { return null; }
        public virtual string? upload_mime () { return null; }
        public virtual string? format () { return null; }
        /** False when the editor has nothing to send (an image without a new file keeps the stored one). */
        public virtual bool has_value () { return true; }

        protected void init (string identifier, string name, string datatype, bool required, string? description) {
            this.identifier = identifier;
            this.name = name;
            this.datatype = datatype;
            this.required = required;
            this.description = description;
            error_label = Ui.label ("", { "error", "caption" });
            error_label.visible = false;
            error_label.accessible_role = Gtk.AccessibleRole.ALERT;
        }

        public void show_error (string? message) {
            error_label.visible = message != null;
            error_label.label = message ?? "";
        }

        public Gtk.Widget error_widget () {
            return error_label;
        }

        public virtual string? check () {
            var m = FieldValue.validate (datatype, value (), required);
            if (m == null && required && FieldValue.is_file (datatype) && !has_value () && upload () == null) m = _("This field is required.");
            show_error (m);
            return m;
        }

        protected string title () {
            return required ? _("%s (required)").printf (name) : name;
        }
    }

    class EntryEditor : FieldEditor {
        Adw.EntryRow row;
        public EntryEditor (string identifier, string name, string datatype, bool required, string? description) {
            init (identifier, name, datatype, required, description);
            row = new Adw.EntryRow ();
            row.title = title ();
            if (datatype == "ezemail") row.input_purpose = Gtk.InputPurpose.EMAIL;
            if (datatype == "ezinteger") row.input_purpose = Gtk.InputPurpose.NUMBER;
            if (datatype == "ezfloat") row.input_purpose = Gtk.InputPurpose.NUMBER;
            if (description != null && description != "") row.tooltip_text = description;
            row.changed.connect (() => { show_error (null); changed (); });
        }
        public override Gtk.Widget widget () { return row; }
        public override string value () {
            if (datatype == "ezinteger") return FieldValue.integer (row.text) ?? row.text;
            if (datatype == "ezfloat") return FieldValue.decimal (row.text) ?? row.text;
            return row.text;
        }
        public override void set_value (string? v) { row.text = v ?? ""; }
    }

    class TextEditor : FieldEditor {
        Gtk.TextView view;
        Gtk.Box box;
        public TextEditor (string identifier, string name, string datatype, bool required, string? description) {
            init (identifier, name, datatype, required, description);
            box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.add_css_class ("exp-field");
            var l = Ui.label (title (), { "heading" });
            box.append (l);
            view = new Gtk.TextView ();
            view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
            view.top_margin = view.bottom_margin = view.left_margin = view.right_margin = 10;
            view.height_request = 120;
            view.add_css_class ("card");
            view.update_relation (Gtk.AccessibleRelation.LABELLED_BY, l, null, -1);
            view.buffer.changed.connect (() => { show_error (null); changed (); });
            box.append (view);
            if (description != null && description != "") box.append (Ui.label (description, { "caption", "dim-label" }));
        }
        public override Gtk.Widget widget () { return box; }
        public override string value () { return view.buffer.text; }
        public override void set_value (string? v) { view.buffer.text = v ?? ""; }
    }

    class SwitchEditor : FieldEditor {
        Adw.SwitchRow row;
        public SwitchEditor (string identifier, string name, bool required, string? description) {
            init (identifier, name, "ezboolean", required, description);
            row = new Adw.SwitchRow ();
            row.title = name;
            if (description != null) row.subtitle = description;
            row.notify["active"].connect (() => changed ());
        }
        public override Gtk.Widget widget () { return row; }
        public override string value () { return FieldValue.boolean (row.active); }
        public override void set_value (string? v) { row.active = v == "1" || v == "true"; }
    }

    /** ezdate, ezdatetime, eztime: a calendar and hour/minute fields in a popover; the time zone is shown. */
    class DateEditor : FieldEditor {
        Adw.ActionRow row;
        Gtk.Calendar? calendar = null;
        Gtk.SpinButton? hour = null;
        Gtk.SpinButton? minute = null;
        Gtk.Switch empty_switch;
        bool has = false;

        public DateEditor (string identifier, string name, string datatype, bool required, string? description) {
            init (identifier, name, datatype, required, description);
            row = new Adw.ActionRow ();
            row.title = title ();
            var pop_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            pop_box.margin_top = pop_box.margin_bottom = pop_box.margin_start = pop_box.margin_end = 8;
            if (datatype != "eztime") {
                calendar = new Gtk.Calendar ();
                calendar.day_selected.connect (() => { has = true; update (); });
                pop_box.append (calendar);
            }
            if (datatype != "ezdate") {
                var tb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
                hour = new Gtk.SpinButton.with_range (0, 23, 1);
                hour.update_property (Gtk.AccessibleProperty.LABEL, _("Hour"), -1);
                minute = new Gtk.SpinButton.with_range (0, 59, 1);
                minute.update_property (Gtk.AccessibleProperty.LABEL, _("Minute"), -1);
                hour.orientation = minute.orientation = Gtk.Orientation.VERTICAL;
                hour.value_changed.connect (() => { has = true; update (); });
                minute.value_changed.connect (() => { has = true; update (); });
                tb.append (hour);
                tb.append (new Gtk.Label (":"));
                tb.append (minute);
                tb.halign = Gtk.Align.CENTER;
                pop_box.append (tb);
                pop_box.append (Ui.label (_("Time zone: %s").printf (new TimeZone.local ().get_identifier ()), { "caption", "dim-label" }));
            }
            var clear = new Gtk.Button.with_mnemonic (_("_Clear"));
            clear.clicked.connect (() => { has = false; update (); });
            pop_box.append (clear);
            var pop = new Gtk.Popover ();
            pop.child = pop_box;
            var mb = new Gtk.MenuButton ();
            mb.icon_name = datatype == "eztime" ? "preferences-system-time-symbolic" : "x-office-calendar-symbolic";
            mb.popover = pop;
            mb.valign = Gtk.Align.CENTER;
            mb.add_css_class ("flat");
            mb.tooltip_text = _("Choose");
            mb.update_property (Gtk.AccessibleProperty.LABEL, _("Choose %s").printf (name), -1);
            row.add_suffix (mb);
            row.activatable_widget = mb;
            empty_switch = new Gtk.Switch ();
            update ();
        }

        void update () {
            if (!has) { row.subtitle = _("Not set"); changed (); return; }
            var dt = moment ();
            row.subtitle = datatype == "ezdate" ? dt.format ("%x") : (datatype == "eztime" ? dt.format ("%H:%M") : dt.format ("%x %H:%M"));
            show_error (null);
            changed ();
        }

        DateTime moment () {
            var now = new DateTime.now_local ();
            int y = now.get_year (), m = now.get_month (), d = now.get_day_of_month ();
            if (calendar != null) {
                var c = calendar.get_date ();
                y = c.get_year (); m = c.get_month (); d = c.get_day_of_month ();
            }
            int h = hour != null ? (int) hour.value : 0;
            int mi = minute != null ? (int) minute.value : 0;
            return new DateTime.local (y, m, d, h, mi, 0);
        }

        public override Gtk.Widget widget () { return row; }

        public override string value () {
            if (!has) return "";
            var dt = moment ();
            switch (datatype) {
            case "ezdate": return FieldValue.date (dt.get_year (), dt.get_month (), dt.get_day_of_month ());
            case "eztime": return FieldValue.time (dt.get_hour (), dt.get_minute ());
            default: return FieldValue.datetime (dt);
            }
        }

        public override void set_value (string? v) {
            has = false;
            if (v != null && v != "" && v != "0") {
                if (datatype == "eztime") {
                    var parts = v.split (":");
                    if (parts.length >= 2 && hour != null) {
                        hour.value = int.parse (parts[0]);
                        minute.value = int.parse (parts[1]);
                        has = true;
                    } else if (hour != null) {
                        var secs = int.parse (v);
                        hour.value = secs / 3600;
                        minute.value = (secs / 60) % 60;
                        has = true;
                    }
                } else {
                    DateTime? dt = null;
                    if (/^[0-9]+$/.match (v)) dt = new DateTime.from_unix_local (int64.parse (v));
                    else dt = new DateTime.from_iso8601 (v, new TimeZone.local ());
                    if (dt != null) {
                        if (calendar != null) calendar.select_day (dt);
                        if (hour != null) { hour.value = dt.get_hour (); minute.value = dt.get_minute (); }
                        has = true;
                    }
                }
            }
            update ();
        }
    }

    class UrlEditor : FieldEditor {
        Adw.EntryRow address;
        Adw.EntryRow label;
        Gtk.Box box;
        public UrlEditor (string identifier, string name, bool required, string? description) {
            init (identifier, name, "ezurl", required, description);
            address = new Adw.EntryRow ();
            address.title = title ();
            address.input_purpose = Gtk.InputPurpose.URL;
            label = new Adw.EntryRow ();
            label.title = _("Link Text");
            address.changed.connect (() => { show_error (null); changed (); });
            label.changed.connect (() => changed ());
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            lb.append (address);
            lb.append (label);
            box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            box.append (lb);
        }
        public override Gtk.Widget widget () { return box; }
        public override string value () { return FieldValue.url (address.text, label.text) ?? address.text; }
        public override void set_value (string? v) {
            var parts = (v ?? "").split ("|", 2);
            address.text = parts.length > 0 ? parts[0] : "";
            label.text = parts.length > 1 ? parts[1] : "";
        }
        public override string? check () {
            var m = base.check ();
            if (m == null && address.text.strip () != "" && FieldValue.url (address.text, label.text) == null) {
                m = _("Enter an address that starts with https://, http://, mailto: or tel:.");
                show_error (m);
            }
            return m;
        }
    }

    /** ezimage, ezbinaryfile (and ezmedia): pick a file; images show a preview and take an alternative text. */
    class FileEditor : FieldEditor {
        Adw.ActionRow row;
        Adw.EntryRow? alt = null;
        Gtk.Picture? preview = null;
        File? chosen = null;
        string? mime = null;
        string? stored = null;
        Gtk.Box box;
        weak Window win;

        public FileEditor (Window win, string identifier, string name, string datatype, bool required, string? description) {
            init (identifier, name, datatype, required, description);
            this.win = win;
            row = new Adw.ActionRow ();
            row.title = title ();
            row.subtitle = _("No file");
            if (datatype == "ezimage") {
                preview = new Gtk.Picture ();
                preview.set_size_request (64, 64);
                preview.content_fit = Gtk.ContentFit.COVER;
                preview.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                preview.visible = false;
                row.add_prefix (preview);
            }
            var pick = new Gtk.Button.with_mnemonic (_("C_hoose…"));
            pick.valign = Gtk.Align.CENTER;
            pick.update_property (Gtk.AccessibleProperty.LABEL, _("Choose a file for %s").printf (name), -1);
            pick.clicked.connect (() => choose.begin ());
            row.add_suffix (pick);
            var remove = new Gtk.Button.from_icon_name ("edit-clear-symbolic");
            remove.valign = Gtk.Align.CENTER;
            remove.add_css_class ("flat");
            remove.tooltip_text = _("Remove the new file");
            remove.clicked.connect (() => {
                chosen = null;
                row.subtitle = stored ?? _("No file");
                if (preview != null) { preview.paintable = null; preview.visible = false; }
                changed ();
            });
            row.add_suffix (remove);
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            lb.append (row);
            if (datatype == "ezimage") {
                alt = new Adw.EntryRow ();
                alt.title = _("Alternative Text");
                alt.tooltip_text = _("Describe the image for people who cannot see it.");
                alt.changed.connect (() => changed ());
                lb.append (alt);
            }
            box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            box.append (lb);
        }

        async void choose () {
            var dlg = new Gtk.FileDialog ();
            dlg.title = _("Choose a File for %s").printf (name);
            if (datatype == "ezimage") {
                var f = new Gtk.FileFilter ();
                f.name = _("Images");
                f.add_mime_type ("image/*");
                var filters = new ListStore (typeof (Gtk.FileFilter));
                filters.append (f);
                dlg.filters = filters;
            }
            try {
                var file = yield dlg.open (win, null);
                if (file == null) return;
                var info = yield file.query_info_async ("standard::content-type,standard::size,standard::display-name", FileQueryInfoFlags.NONE, Priority.DEFAULT, null);
                chosen = file;
                mime = ContentType.get_mime_type (info.get_content_type ()) ?? "application/octet-stream";
                row.subtitle = Markup.escape_text ("%s · %s".printf (info.get_display_name (), Format.size (info.get_size ())));
                if (preview != null) {
                    try { preview.paintable = Gdk.Texture.from_file (file); preview.visible = true; } catch (Error e) { }
                }
                show_error (null);
                changed ();
            } catch (Error e) {
                // dismissed
            }
        }

        public override Gtk.Widget widget () { return box; }
        public override string value () { return alt != null ? alt.text : (chosen != null ? chosen.get_basename () : ""); }
        public override void set_value (string? v) {
            stored = v != null && v != "" ? v : null;
            if (stored != null) row.subtitle = Markup.escape_text (stored);
            if (alt != null && v != null && !v.has_prefix ("/") && !v.contains ("|")) alt.text = v;
        }
        public override File? upload () { return chosen; }
        public override string? upload_mime () { return mime; }
        public override bool has_value () { return chosen != null || stored != null; }

        public override string? check () {
            var m = base.check ();
            if (m == null && datatype == "ezimage" && chosen != null && win.config.require_alt_text && (alt == null || alt.text.strip () == "")) {
                m = _("Describe the image (alternative text).");
                show_error (m);
            }
            return m;
        }
    }

    /** ezselection: a choice from the options of the class (single; G6: the class contract does not say multi). */
    class SelectionEditor : FieldEditor {
        Adw.ComboRow row;
        string[] names = {};
        public SelectionEditor (string identifier, string name, bool required, string? description, GenericArray<Exponential.SelectionOption>? options) {
            init (identifier, name, "ezselection", required, description);
            row = new Adw.ComboRow ();
            row.title = title ();
            names += "";
            var model = new Gtk.StringList (null);
            model.append (_("None"));
            if (options != null) foreach (var o in options.data) {
                var n = Ui.str (o.raw, "name", Ui.str (o.raw, "identifier"));
                names += n;
                model.append (n);
            }
            row.model = model;
            row.notify["selected"].connect (() => changed ());
        }
        public override Gtk.Widget widget () { return row; }
        public override string value () {
            var i = (int) row.selected;
            return i > 0 && i < names.length ? FieldValue.selection ({ names[i] }) : "";
        }
        public override void set_value (string? v) {
            row.selected = 0;
            if (v == null) return;
            var first = v.split ("|")[0];
            for (int i = 1; i < names.length; i++) if (names[i] == first) row.selected = i;
        }
    }

    /** ezkeyword: words separated by commas, shown as chips. */
    class KeywordEditor : FieldEditor {
        Adw.EntryRow row;
        public KeywordEditor (string identifier, string name, bool required, string? description) {
            init (identifier, name, "ezkeyword", required, description);
            row = new Adw.EntryRow ();
            row.title = _("%s (separated by commas)").printf (title ());
            row.changed.connect (() => changed ());
        }
        public override Gtk.Widget widget () { return row; }
        public override string value () { return FieldValue.keywords (row.text.split (",")); }
        public override void set_value (string? v) { row.text = string.joinv (", ", FieldValue.split_keywords (v)); }
    }

    /** ezobjectrelation(list): a content picker (search) with reorder and remove. */
    class RelationEditor : FieldEditor {
        weak Window win;
        bool multiple;
        Gtk.ListBox list;
        Gtk.Box box;
        GenericArray<Json.Object> items = new GenericArray<Json.Object> ();

        public RelationEditor (Window win, string identifier, string name, string datatype, bool required, string? description) {
            init (identifier, name, datatype, required, description);
            this.win = win;
            multiple = datatype == "ezobjectrelationlist";
            box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var l = Ui.label (title (), { "heading" });
            l.hexpand = true;
            head.append (l);
            var add = new Gtk.Button.with_mnemonic (multiple ? _("_Add…") : _("C_hoose…"));
            add.update_property (Gtk.AccessibleProperty.LABEL, _("Choose content for %s").printf (name), -1);
            add.clicked.connect (() => {
                var picker = new ContentPicker (win);
                picker.picked.connect ((o) => {
                    if (!multiple) items.remove_range (0, items.length);
                    items.add (o);
                    rebuild ();
                });
                picker.present (win);
            });
            head.append (add);
            box.append (head);
            list = new Gtk.ListBox ();
            list.add_css_class ("boxed-list");
            list.selection_mode = Gtk.SelectionMode.NONE;
            box.append (list);
            rebuild ();
        }

        void rebuild () {
            list.remove_all ();
            if (items.length == 0) {
                var r = new Adw.ActionRow ();
                r.title = _("Nothing chosen");
                list.append (r);
            }
            for (int i = 0; i < items.length; i++) {
                var o = items[i];
                var r = new Adw.ActionRow ();
                r.title = Markup.escape_text (Ui.str (o, "name", "#" + Ui.str (o, "id")));
                r.subtitle = Ui.str (o, "classIdentifier");
                var idx = i;
                if (multiple) {
                    var up = new Gtk.Button.from_icon_name ("go-up-symbolic");
                    up.add_css_class ("flat");
                    up.valign = Gtk.Align.CENTER;
                    up.sensitive = i > 0;
                    up.tooltip_text = _("Move Up");
                    up.clicked.connect (() => { var t = items[idx - 1]; items[idx - 1] = items[idx]; items[idx] = t; rebuild (); });
                    r.add_suffix (up);
                    var down = new Gtk.Button.from_icon_name ("go-down-symbolic");
                    down.add_css_class ("flat");
                    down.valign = Gtk.Align.CENTER;
                    down.sensitive = i < items.length - 1;
                    down.tooltip_text = _("Move Down");
                    down.clicked.connect (() => { var t = items[idx + 1]; items[idx + 1] = items[idx]; items[idx] = t; rebuild (); });
                    r.add_suffix (down);
                }
                var rm = new Gtk.Button.from_icon_name ("list-remove-symbolic");
                rm.add_css_class ("flat");
                rm.valign = Gtk.Align.CENTER;
                rm.tooltip_text = _("Remove");
                rm.update_property (Gtk.AccessibleProperty.LABEL, _("Remove %s").printf (Ui.str (o, "name")), -1);
                rm.clicked.connect (() => { items.remove_index (idx); rebuild (); });
                r.add_suffix (rm);
                list.append (r);
            }
            changed ();
        }

        public override Gtk.Widget widget () { return box; }

        public override string value () {
            int64[] ids = {};
            foreach (var o in items.data) ids += Ui.num (o, "id");
            return multiple ? FieldValue.relation_list (ids) : FieldValue.relation (ids.length > 0 ? ids[0] : 0);
        }

        public override void set_value (string? v) {
            items.remove_range (0, items.length);
            if (v == null) { rebuild (); return; }
            foreach (var part in v.split (multiple ? "-" : ",")) {
                var id = int64.parse (part.strip ());
                if (id <= 0) continue;
                var o = new Json.Object ();
                o.set_int_member ("id", id);
                items.add (o);
                resolve.begin (o);
            }
            rebuild ();
        }

        async void resolve (Json.Object o) {
            try {
                var a = yield win.workspace.client.fetch ("/content/%lld".printf (Ui.num (o, "id")), null);
                var c = a.node.get_object ();
                o.set_string_member ("name", Ui.str (c, "name"));
                o.set_string_member ("classIdentifier", Ui.str (c, "classIdentifier"));
                rebuild ();
            } catch (Error e) {
            }
        }
    }

    /** Anything without an editor: the stored value read-only and a link to edit it on the website (spec 9). */
    class GenericEditor : FieldEditor {
        Adw.ActionRow row;
        string? stored = null;
        public GenericEditor (Window win, int64 content_id, string identifier, string name, string datatype, string? description) {
            init (identifier, name, datatype, false, description);
            row = new Adw.ActionRow ();
            row.title = name;
            row.subtitle = _("Not editable in the app");
            if (content_id > 0) {
                var b = new Gtk.Button.with_label (_("Edit on the Website"));
                b.valign = Gtk.Align.CENTER;
                b.clicked.connect (() => win.open_uri (win.workspace.client.base_url () + "/content/edit/%lld".printf (content_id)));
                row.add_suffix (b);
            }
        }
        public override Gtk.Widget widget () { return row; }
        public override string value () { return stored ?? ""; }
        public override void set_value (string? v) {
            stored = v;
            if (v != null && v != "") row.subtitle = Markup.escape_text (v.length > 120 ? v.substring (0, 120) + "…" : v);
        }
        public override bool has_value () { return false; }
    }

    namespace Editors {
        public FieldEditor? create (Window win, int64 content_id, string identifier, string name, string datatype, bool required,
                                    string? description, GenericArray<Exponential.SelectionOption>? options) {
            if (datatype in FieldValue.HIDDEN) return null;
            switch (datatype) {
            case "ezstring": case "ezemail": case "ezinteger": case "ezfloat": case "ezisbn":
                return new EntryEditor (identifier, name, datatype, required, description);
            case "eztext":
                return new TextEditor (identifier, name, datatype, required, description);
            case "ezxmltext":
                return new RichTextEditor (identifier, name, required, description);
            case "ezboolean":
                return new SwitchEditor (identifier, name, required, description);
            case "ezdate": case "ezdatetime": case "eztime":
                return new DateEditor (identifier, name, datatype, required, description);
            case "ezurl":
                return new UrlEditor (identifier, name, required, description);
            case "ezimage": case "ezbinaryfile": case "ezmedia":
                return new FileEditor (win, identifier, name, datatype, required, description);
            case "ezselection":
                return new SelectionEditor (identifier, name, required, description, options);
            case "ezobjectrelation": case "ezobjectrelationlist":
                return new RelationEditor (win, identifier, name, datatype, required, description);
            case "ezkeyword":
                return new KeywordEditor (identifier, name, required, description);
            default:
                return new GenericEditor (win, content_id, identifier, name, datatype, description);
            }
        }
    }

    /** A dialog that finds content by search and gives the one chosen. */
    public class ContentPicker : Adw.Dialog {
        public signal void picked (Json.Object content);
        weak Window win;
        Gtk.ListBox results;
        Gtk.SearchEntry entry;
        uint debounce = 0;

        public ContentPicker (Window win) {
            this.win = win;
            title = _("Choose Content");
            content_width = 520;
            content_height = 560;
            var tv = new Adw.ToolbarView ();
            var hb = new Adw.HeaderBar ();
            tv.add_top_bar (hb);
            entry = new Gtk.SearchEntry ();
            entry.placeholder_text = _("Search by name");
            entry.margin_start = entry.margin_end = 12;
            entry.margin_top = 6;
            entry.update_property (Gtk.AccessibleProperty.LABEL, _("Search by name"), -1);
            results = new Gtk.ListBox ();
            results.add_css_class ("boxed-list");
            results.selection_mode = Gtk.SelectionMode.NONE;
            results.margin_start = results.margin_end = 12;
            results.margin_top = results.margin_bottom = 12;
            var sc = new Gtk.ScrolledWindow ();
            sc.vexpand = true;
            sc.child = results;
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            box.append (entry);
            box.append (sc);
            tv.content = box;
            child = tv;
            entry.search_changed.connect (() => {
                if (debounce != 0) Source.remove (debounce);
                debounce = Timeout.add (300, () => { debounce = 0; run.begin (); return false; });
            });
            focus_widget = entry;
        }

        async void run () {
            var q = entry.text.strip ();
            if (q.length < 2) return;
            try {
                var a = yield win.workspace.client.fetch ("/search?q=" + Uri.escape_string (q, null, false) + "&limit=25", null);
                results.remove_all ();
                foreach (var e in a.node.get_object ().get_array_member ("items").get_elements ()) {
                    var o = e.get_object ();
                    var r = new Adw.ActionRow ();
                    r.title = Markup.escape_text (Ui.str (o, "name"));
                    r.subtitle = Ui.str (o, "className", Ui.str (o, "classIdentifier"));
                    r.activatable = true;
                    r.activated.connect (() => { picked (o); close (); });
                    results.append (r);
                }
            } catch (Error e) {
                win.toast (e.message);
            }
        }
    }

    /** A picker of a location (browse the tree), for the parent of new content and the folder of uploads. */
    public class LocationPicker : Adw.Dialog {
        public signal void picked (int64 location_id, string name);
        weak Window win;
        Adw.NavigationView nav;

        public LocationPicker (Window win, string heading) {
            this.win = win;
            title = heading;
            content_width = 520;
            content_height = 600;
            nav = new Adw.NavigationView ();
            child = nav;
            push.begin (win.workspace.caps.root_node_id);
        }

        async void push (int64 id) {
            var tv = new Adw.ToolbarView ();
            var hb = new Adw.HeaderBar ();
            tv.add_top_bar (hb);
            var page = new Adw.NavigationPage (tv, title);
            var list = new Gtk.ListBox ();
            list.add_css_class ("boxed-list");
            list.selection_mode = Gtk.SelectionMode.NONE;
            list.margin_start = list.margin_end = list.margin_top = list.margin_bottom = 12;
            var choose = new Gtk.Button.with_mnemonic (_("_Choose This Location"));
            choose.add_css_class ("suggested-action");
            choose.add_css_class ("pill");
            choose.halign = Gtk.Align.CENTER;
            choose.margin_bottom = 12;
            string name = "#%lld".printf (id);
            choose.clicked.connect (() => { picked (id, name); close (); });
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            var sc = new Gtk.ScrolledWindow ();
            sc.vexpand = true;
            sc.child = list;
            box.append (sc);
            box.append (choose);
            tv.content = box;
            nav.push (page);
            try {
                var self_a = yield win.workspace.client.fetch ("/locations/%lld".printf (id), null);
                name = Ui.str (self_a.node.get_object (), "name", name);
                page.title = name;
                yield win.workspace.all_classes ();
                var a = yield win.workspace.client.fetch ("/locations/%lld/children?limit=100".printf (id), null);
                foreach (var e in a.node.get_object ().get_array_member ("items").get_elements ()) {
                    var o = e.get_object ();
                    if (!win.workspace.is_container (Ui.str (o, "classIdentifier"))) continue;
                    int64 loc = Ui.num (o, "mainLocationId");
                    if (o.has_member ("location") && o.get_member ("location").get_node_type () == Json.NodeType.OBJECT) loc = Ui.num (o.get_object_member ("location"), "id");
                    var r = new Adw.ActionRow ();
                    r.title = Markup.escape_text (Ui.str (o, "name"));
                    r.activatable = true;
                    r.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
                    r.activated.connect (() => push.begin (loc));
                    list.append (r);
                }
            } catch (Error e) {
                win.toast (e.message);
            }
        }
    }
}
