// SPDX-License-Identifier: GPL-2.0-or-later
// Editor mode (spec 4): E1 My drafts, E2 Create, E3 Edit, E4 Media. Writes go through the GraphQL documents of
// contract/graphql; nothing is retried automatically; new content gets remoteId "app-<uuid>" (spec 15).

namespace Exp {

    /** One field to write: its value, and a file when it has one. */
    public class FieldInput : Object {
        public string identifier;
        public string value;
        public string? format;
        public File? file;
        public string? mime;
    }

    /** The mutations of a draft, shared by the edit page and the pending saves (spec 8). */
    public class DraftSaver : Object {
        public Workspace workspace { get; construct; }
        public DraftSaver (Workspace w) { Object (workspace: w); }

        Json.Object variables_with_fields (GenericArray<FieldInput> fields, out string[] paths, out File[] files, out string[] mimes) {
            var v = new Json.Object ();
            var arr = new Json.Array ();
            string[] p = {};
            File[] f = {};
            string[] m = {};
            for (int i = 0; i < fields.length; i++) {
                var fi = fields[i];
                var o = new Json.Object ();
                o.set_string_member ("identifier", fi.identifier);
                o.set_string_member ("value", fi.value);
                if (fi.format != null) o.set_string_member ("format", fi.format);
                if (fi.file != null) {
                    o.set_null_member ("upload");
                    p += "variables.fields.%d.upload".printf (i);
                    f += fi.file;
                    m += fi.mime ?? "application/octet-stream";
                }
                arr.add_object_element (o);
            }
            v.set_array_member ("fields", arr);
            paths = p; files = f; mimes = m;
            return v;
        }

        async Json.Object run (string operation, Json.Object v, string[] paths, File[] files, string[] mimes) throws Error {
            var doc = Documents.get ("content.graphql");
            if (files.length > 0) return yield workspace.client.graphql_upload (doc, operation, v, paths, files, mimes, null);
            return yield workspace.client.graphql (doc, operation, v);
        }

        /** Saves the draft: creates the content on the first save, else a new or updated draft version. */
        public async Json.Object save (DraftRef d, GenericArray<FieldInput> fields, bool publish) throws Error {
            string[] paths; File[] files; string[] mimes;
            var v = variables_with_fields (fields, out paths, out files, out mimes);
            if (d.language != "") v.set_string_member ("language", d.language);
            Json.Object r;
            if (d.content_id == 0) {
                v.set_int_member ("parentId", d.parent_location_id);
                v.set_string_member ("classIdentifier", d.class_identifier);
                v.set_string_member ("remoteId", "app-" + d.local_id);
                v.set_boolean_member ("publish", publish);
                r = (yield run ("CreateContent", v, paths, files, mimes)).get_object_member ("createContent");
            } else if (!publish && d.version > 0 && !d.local_only) {
                v.set_int_member ("id", d.content_id);
                v.set_int_member ("version", d.version);
                try {
                    r = (yield run ("UpdateDraft", v, paths, files, mimes)).get_object_member ("updateDraft");
                } catch (Error e) {
                    var k = Failures.kind_of (e);
                    if (k == FailureKind.BAD_INPUT || k == FailureKind.CONFLICT || k == FailureKind.NETWORK || k == FailureKind.UNAUTHORIZED) throw e;
                    // DraftEditing is off on the site (G4): every save is a new version
                    v.remove_member ("version");
                    v.set_boolean_member ("publish", false);
                    r = (yield run ("UpdateContent", v, paths, files, mimes)).get_object_member ("updateContent");
                }
            } else {
                v.set_int_member ("id", d.content_id);
                v.set_boolean_member ("publish", publish);
                r = (yield run ("UpdateContent", v, paths, files, mimes)).get_object_member ("updateContent");
            }
            apply (d, r);
            return r;
        }

        public async Json.Object publish_draft (DraftRef d, int64 expected) throws Error {
            var v = new Json.Object ();
            v.set_int_member ("id", d.content_id);
            v.set_int_member ("version", d.version);
            if (expected > 0) v.set_int_member ("expectedVersion", expected);
            var r = (yield workspace.client.graphql (Documents.get ("content.graphql"), "PublishDraft", v)).get_object_member ("publishDraft");
            apply (d, r);
            return r;
        }

        public async void discard (DraftRef d) throws Error {
            if (d.content_id == 0 || d.version == 0 || d.local_only) return;
            var v = new Json.Object ();
            v.set_int_member ("id", d.content_id);
            v.set_int_member ("version", d.version);
            yield workspace.client.graphql (Documents.get ("content.graphql"), "DiscardDraft", v);
        }

        void apply (DraftRef d, Json.Object r) {
            if (r.has_member ("contentId") && !r.get_member ("contentId").is_null ()) d.content_id = r.get_int_member ("contentId");
            if (r.has_member ("version") && !r.get_member ("version").is_null ()) d.version = r.get_int_member ("version");
            d.local_only = false;
            d.pending_save = false;
            d.modified = get_real_time () / 1000000;
        }

        /** Sends the saves that waited for a connection, in order (spec 8). Publish is never queued. */
        public async int flush_pending () {
            int n = 0;
            if (workspace.client == null || !workspace.signed_in ()) return 0;
            var pending = workspace.store.drafts_of (workspace.site.id);
            foreach (var d in pending.data) {
                if (!d.pending_save || d.form == null) continue;
                var fields = new GenericArray<FieldInput> ();
                foreach (var k in d.form.get_members ()) {
                    var fi = new FieldInput ();
                    fi.identifier = k;
                    var fo = d.form.get_object_member (k);
                    fi.value = fo.get_string_member_with_default ("value", "");
                    var fmt = fo.get_string_member_with_default ("format", "");
                    fi.format = fmt != "" ? fmt : null;
                    if (fo.get_boolean_member_with_default ("send", true)) fields.add (fi);
                }
                try {
                    yield save (d, fields, false);
                    n++;
                } catch (Error e) {
                    break;
                }
            }
            if (n > 0) workspace.store.save ();
            return n;
        }
    }

    /** E1: the drafts this device knows (G3: no server operation lists a user's drafts). */
    public class DraftsPage : Page {
        public DraftsPage (Window win) {
            base (win, Destination.DRAFTS.title (), "drafts");
            var add = new Gtk.Button.from_icon_name ("list-add-symbolic");
            add.tooltip_text = _("Create");
            add.clicked.connect (() => win.select (Destination.CREATE));
            header.pack_start (add);
        }

        public override void reload () {
            var drafts = win.workspace.store.drafts_of (win.workspace.site.id);
            if (drafts.length == 0) {
                show_status ("document-edit-symbolic", _("No Drafts"),
                    _("Drafts you create or edit in the app appear here."));
                return;
            }
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            var pending = 0;
            foreach (var d in drafts.data) {
                var row = new Adw.ActionRow ();
                row.title = Markup.escape_text (d.name != "" ? d.name : _("Untitled"));
                var dt = new DateTime.from_unix_local (d.modified);
                row.subtitle = Markup.escape_text ("%s · %s · %s".printf (d.class_identifier, d.language != "" ? d.language : _("main language"), dt.format ("%x %X")));
                row.activatable = true;
                if (d.pending_save) {
                    pending++;
                    var icon = new Gtk.Image.from_icon_name ("network-offline-symbolic");
                    icon.tooltip_text = _("Waiting for a connection to save");
                    icon.update_property (Gtk.AccessibleProperty.LABEL, _("Waiting for a connection to save"), -1);
                    row.add_suffix (icon);
                } else if (d.local_only) {
                    var tag = new Gtk.Label (_("On this device"));
                    tag.add_css_class ("exp-tag");
                    tag.valign = Gtk.Align.CENTER;
                    row.add_suffix (tag);
                }
                var dd = d;
                var discard = new Gtk.Button.from_icon_name ("user-trash-symbolic");
                discard.add_css_class ("flat");
                discard.valign = Gtk.Align.CENTER;
                discard.tooltip_text = _("Discard Draft");
                discard.update_property (Gtk.AccessibleProperty.LABEL, _("Discard draft %s").printf (d.name), -1);
                discard.clicked.connect (() => confirm_discard (dd));
                row.add_suffix (discard);
                row.activated.connect (() => win.push (new EditPage (win, dd)));
                lb.append (row);
            }
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.margin_top = 12; box.margin_bottom = 24; box.margin_start = 12; box.margin_end = 12;
            if (pending > 0) {
                var send = new Gtk.Button.with_mnemonic (_("_Send Waiting Saves"));
                send.halign = Gtk.Align.END;
                send.clicked.connect (() => flush.begin ());
                box.append (send);
            }
            box.append (lb);
            var s = new Gtk.ScrolledWindow ();
            s.hscrollbar_policy = Gtk.PolicyType.NEVER;
            s.child = Ui.clamp (box, 900);
            set_body (s);
        }

        async void flush () {
            var n = yield new DraftSaver (win.workspace).flush_pending ();
            win.toast (ngettext ("%d draft saved.", "%d drafts saved.", n).printf (n));
            reload ();
        }

        void confirm_discard (DraftRef d) {
            var dlg = new Adw.AlertDialog (_("Discard Draft?"), _("The changes of this draft are lost."));
            dlg.add_response ("cancel", _("_Cancel"));
            dlg.add_response ("discard", _("_Discard"));
            dlg.set_response_appearance ("discard", Adw.ResponseAppearance.DESTRUCTIVE);
            dlg.response.connect ((r) => {
                if (r != "discard") return;
                discard.begin (d);
            });
            dlg.present (win);
        }

        async void discard (DraftRef d) {
            try {
                yield new DraftSaver (win.workspace).discard (d);
            } catch (Error e) {
                win.toast (e.message);
                if (Failures.kind_of (e) == FailureKind.NETWORK) return;
            }
            win.workspace.store.drafts.remove (d);
            win.workspace.store.save ();
            reload ();
        }
    }

    /** E2: parent location, then class, then language; then E3. */
    public class CreatePage : Page {
        int64 parent_id;
        string parent_name = "";
        string? class_id;
        Adw.PreferencesPage prefs;
        Adw.ActionRow parent_row;
        Adw.PreferencesGroup classes_group;
        Adw.ComboRow? language_row = null;

        public CreatePage (Window win, int64 parent_id, string? class_identifier = null) {
            base (win, Destination.CREATE.title (), "create");
            this.parent_id = parent_id;
            this.class_id = class_identifier;
            prefs = new Adw.PreferencesPage ();
            var g1 = new Adw.PreferencesGroup ();
            g1.title = _("Where");
            parent_row = new Adw.ActionRow ();
            parent_row.title = _("Parent Location");
            parent_row.subtitle = _("Choose where the new content goes");
            parent_row.activatable = true;
            parent_row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
            parent_row.activated.connect (() => {
                var p = new LocationPicker (win, _("Parent Location"));
                p.picked.connect ((id, name) => { this.parent_id = id; parent_name = name; update_parent (); load_classes.begin (); });
                p.present (win);
            });
            g1.add (parent_row);
            prefs.add (g1);
            classes_group = new Adw.PreferencesGroup ();
            classes_group.title = _("What");
            classes_group.description = _("Choose a location first.");
            prefs.add (classes_group);
            var langs = win.workspace.caps.languages;
            if (langs.length > 1) {
                var g3 = new Adw.PreferencesGroup ();
                g3.title = _("Language");
                language_row = new Adw.ComboRow ();
                language_row.title = _("Language");
                language_row.model = new Gtk.StringList (langs);
                g3.add (language_row);
                prefs.add (g3);
            }
            set_body (prefs);
        }

        public override void reload () {
            if (parent_id > 0) {
                update_parent ();
                load_classes.begin ();
            }
        }

        void update_parent () {
            parent_row.subtitle = parent_name != "" ? Markup.escape_text (parent_name) : "#%lld".printf (parent_id);
        }

        async void load_classes () {
            var all = yield win.workspace.all_classes ();
            string[]? allowed = null;
            // set access: the classes the user may create below the parent
            if (win.workspace.caps.has_op ("access.capabilities")) {
                try {
                    var a = yield win.workspace.client.operation ("GET", "/access/capabilities?nodeIds=%lld".printf (parent_id));
                    allowed = creatable (a, parent_id);
                } catch (Error e) {
                }
            }
            var g = new Adw.PreferencesGroup ();
            g.title = _("What");
            int n = 0;
            foreach (var c in all.data) {
                if (allowed != null && !(c.identifier in allowed)) continue;
                var row = new Adw.ActionRow ();
                row.title = Markup.escape_text (c.name ?? c.identifier);
                if (c.description != null) row.subtitle = Markup.escape_text (c.description);
                row.activatable = true;
                row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
                var cid = c.identifier;
                row.activated.connect (() => start (cid));
                g.add (row);
                n++;
            }
            if (n == 0) g.description = _("You may not create content here.");
            prefs.remove (classes_group);
            classes_group = g;
            prefs.add (g);
            if (class_id != null && (allowed == null || class_id in allowed)) { var cid = class_id; class_id = null; start (cid); }
        }

        static string[]? creatable (Json.Node n, int64 node) {
            Json.Object? entry = null;
            if (n.get_node_type () == Json.NodeType.OBJECT) {
                var o = n.get_object ();
                var key = node.to_string ();
                if (o.has_member (key)) entry = o.get_object_member (key);
                else if (o.has_member ("nodes")) {
                    var nodes = o.get_member ("nodes");
                    if (nodes.get_node_type () == Json.NodeType.OBJECT && nodes.get_object ().has_member (key)) entry = nodes.get_object ().get_object_member (key);
                    else if (nodes.get_node_type () == Json.NodeType.ARRAY && nodes.get_array ().get_length () > 0) entry = nodes.get_array ().get_object_element (0);
                }
            } else if (n.get_node_type () == Json.NodeType.ARRAY && n.get_array ().get_length () > 0) {
                entry = n.get_array ().get_object_element (0);
            }
            if (entry == null || !entry.has_member ("createClasses")) return null;
            string[] list = {};
            entry.get_array_member ("createClasses").foreach_element ((a, i, e) => list += e.get_string ());
            return list;
        }

        void start (string class_identifier) {
            var d = new DraftRef ();
            d.local_id = Uuid.string_random ();
            d.site_id = win.workspace.site.id;
            d.parent_location_id = parent_id;
            d.class_identifier = class_identifier;
            d.language = language_row != null ? ((Gtk.StringObject) language_row.selected_item).string : "";
            d.name = "";
            d.local_only = true;
            d.modified = get_real_time () / 1000000;
            win.push (new EditPage (win, d));
        }
    }

    /** E3: the form of the class contract with Save draft, Preview, Publish, Discard; autosave every 5 s. */
    public class EditPage : Page {
        DraftRef draft;
        int64 published_version = 0;
        GenericArray<FieldEditor> editors = new GenericArray<FieldEditor> ();
        bool dirty = false;
        bool busy = false;
        uint autosave_id = 0;
        Gtk.Button save_btn;
        Gtk.Button publish_btn;
        SimpleActionGroup actions;
        string? language_arg = null;

        public EditPage.existing (Window win, int64 content_id, string? language) {
            base (win, _("Edit"), "edit-%lld".printf (content_id));
            DraftRef? known = null;
            var known_drafts = win.workspace.store.drafts_of (win.workspace.site.id);
            foreach (var d in known_drafts.data)
                if (d.content_id == content_id && (language == null || d.language == language)) { known = d; break; }
            if (known == null) {
                known = new DraftRef ();
                known.local_id = Uuid.string_random ();
                known.site_id = win.workspace.site.id;
                known.content_id = content_id;
                known.language = language ?? "";
                known.class_identifier = "";
                known.name = "";
                known.modified = get_real_time () / 1000000;
            }
            draft = known;
            language_arg = language;
            build ();
        }

        public EditPage (Window win, DraftRef d) {
            base (win, _("Edit"), "draft-" + d.local_id);
            draft = d;
            build ();
        }

        void build () {
            save_btn = new Gtk.Button.with_mnemonic (_("_Save Draft"));
            save_btn.action_name = "page.save";
            publish_btn = new Gtk.Button.with_mnemonic (_("_Publish"));
            publish_btn.add_css_class ("suggested-action");
            publish_btn.action_name = "page.publish";
            var more = new Gtk.MenuButton ();
            more.icon_name = "view-more-symbolic";
            more.tooltip_text = _("More");
            var m = new GLib.Menu ();
            m.append (_("Pre_view"), "page.preview");
            m.append (_("_Discard Draft"), "page.discard");
            more.menu_model = m;
            header.pack_end (more);
            header.pack_end (publish_btn);
            header.pack_end (save_btn);
            actions = new SimpleActionGroup ();
            var save = new SimpleAction ("save", null);
            save.activate.connect (() => do_save.begin (false));
            actions.add_action (save);
            var publish = new SimpleAction ("publish", null);
            publish.activate.connect (() => do_save.begin (true));
            actions.add_action (publish);
            var preview = new SimpleAction ("preview", null);
            preview.activate.connect (show_preview);
            actions.add_action (preview);
            var discard = new SimpleAction ("discard", null);
            discard.activate.connect (confirm_discard);
            actions.add_action (discard);
            insert_action_group ("page", actions);
            autosave_id = Timeout.add_seconds (5, () => { autosave (); return Source.CONTINUE; });
            hidden.connect (() => autosave ());
            destroy.connect (() => { if (autosave_id != 0) Source.remove (autosave_id); autosave_id = 0; });
        }

        public override void reload () {
            if (editors.length > 0) return;
            show_loading ();
            load.begin ();
        }

        async void load () {
            var values = new HashTable<string, string> (str_hash, str_equal);
            // the stored version (GraphQL content(id, version) with the form fields)
            if (draft.content_id > 0) {
                try {
                    var v = new Json.Object ();
                    v.set_int_member ("id", draft.content_id);
                    if (draft.version > 0 && !draft.local_only) v.set_int_member ("version", draft.version);
                    if (draft.language != "") v.set_string_member ("language", draft.language);
                    var data = yield win.workspace.client.graphql (Documents.get ("content.graphql"), "ContentVersion", v);
                    if (!data.has_member ("content") || data.get_member ("content").is_null ()) throw Failure.from_http (404, null, null, null).to_error ();
                    var c = data.get_object_member ("content");
                    draft.class_identifier = Ui.str (c, "classIdentifier", draft.class_identifier);
                    draft.name = Ui.str (c, "name", draft.name);
                    if (draft.language == "") draft.language = Ui.str (c, "language");
                    published_version = Ui.num (c, "currentVersion");
                    if (c.has_member ("formFields") && c.get_member ("formFields").get_node_type () == Json.NodeType.ARRAY)
                        foreach (var e in c.get_array_member ("formFields").get_elements ()) {
                            var fo = e.get_object ();
                            var val = fo.get_member ("value");
                            values.insert (Ui.str (fo, "identifier"), val == null || val.is_null () ? "" : (val.get_value_type () == typeof (string) ? val.get_string () : Ui.str (fo, "value")));
                        }
                } catch (Error e) {
                    show_error (e);
                    return;
                }
            }
            // the autosaved form wins over the stored values (never lose typing)
            if (draft.form != null) foreach (var k in draft.form.get_members ()) values.insert (k, draft.form.get_object_member (k).get_string_member_with_default ("value", ""));
            var cls = yield win.workspace.content_class (draft.class_identifier);
            if (cls == null || cls.fields == null) {
                show_status ("dialog-warning-symbolic", _("The Form Cannot Be Shown"), _("The content class “%s” is not in the site’s API.").printf (draft.class_identifier));
                return;
            }
            title = draft.content_id > 0 ? _("Edit “%s”").printf (draft.name) : _("New %s").printf (cls.name ?? cls.identifier);
            var page = new Adw.PreferencesPage ();
            var group = new Adw.PreferencesGroup ();
            if (draft.language != "") group.description = _("Language: %s").printf (draft.language);
            page.add (group);
            foreach (var f in cls.fields.data) {
                var ed = Editors.create (win, draft.content_id, f.identifier, f.name ?? f.identifier, f.datatype ?? "", f.required == true, f.description, f.options);
                if (ed == null) continue;
                ed.set_value (values.lookup (f.identifier));
                ed.changed.connect (() => { dirty = true; });
                var holder = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
                var w = ed.widget ();
                if (w is Adw.PreferencesRow) {
                    var lb = new Gtk.ListBox ();
                    lb.add_css_class ("boxed-list");
                    lb.selection_mode = Gtk.SelectionMode.NONE;
                    lb.append (w);
                    holder.append (lb);
                    if (ed.description != null && ed.description != "" && !(w is Adw.SwitchRow)) holder.append (Ui.label (ed.description, { "caption", "dim-label" }));
                } else {
                    holder.append (w);
                }
                holder.append (ed.error_widget ());
                holder.margin_bottom = 12;
                group.add (holder);
                editors.add (ed);
            }
            dirty = false;
            set_body (page);
        }

        GenericArray<FieldInput> inputs () {
            var list = new GenericArray<FieldInput> ();
            foreach (var ed in editors.data) {
                if (ed is GenericEditor) continue;
                var file = ed.upload ();
                if (FieldValue.is_file (ed.datatype) && file == null) continue; // keeps the stored file
                var fi = new FieldInput ();
                fi.identifier = ed.identifier;
                fi.value = ed.value ();
                fi.format = ed.format ();
                fi.file = file;
                fi.mime = ed.upload_mime ();
                list.add (fi);
            }
            return list;
        }

        string current_name () {
            foreach (var ed in editors.data) if (ed.datatype == "ezstring" && ed.value ().strip () != "") return ed.value ().strip ();
            return draft.name;
        }

        /** Keeps the form on this device (spec E3: autosave every 5 s and when leaving). */
        void autosave () {
            if (!dirty || editors.length == 0) return;
            var form = new Json.Object ();
            foreach (var ed in editors.data) {
                if (ed is GenericEditor || FieldValue.is_file (ed.datatype)) continue;
                var o = new Json.Object ();
                o.set_string_member ("value", ed.value ());
                if (ed.format () != null) o.set_string_member ("format", ed.format ());
                form.set_object_member (ed.identifier, o);
            }
            draft.form = form;
            draft.name = current_name ();
            draft.modified = get_real_time () / 1000000;
            var store = win.workspace.store;
            if (store.drafts.find (draft) == false) store.drafts.add (draft);
            store.save ();
            dirty = false;
        }

        bool check_all () {
            Gtk.Widget? first = null;
            foreach (var ed in editors.data) if (ed.check () != null && first == null) first = ed.widget ();
            if (first != null) {
                first.grab_focus ();
                win.toast (_("Please check the marked fields."));
                return false;
            }
            return true;
        }

        async void do_save (bool publish) {
            if (busy || editors.length == 0) return;
            if (!check_all ()) return;
            busy = true;
            save_btn.sensitive = publish_btn.sensitive = false;
            var saver = new DraftSaver (win.workspace);
            dirty = true;
            autosave ();
            try {
                Json.Object r;
                if (publish && draft.content_id > 0 && draft.version > 0 && !draft.local_only) {
                    yield saver.save (draft, inputs (), false);
                    r = yield saver.publish_draft (draft, published_version);
                } else {
                    r = yield saver.save (draft, inputs (), publish);
                }
                var status = Ui.str (r, "status").up ();
                if (publish && status == "PUBLISHED") {
                    finish_draft ();
                    win.toast (_("Published."));
                    var node = Ui.num (r, "nodeId");
                    win.nav.pop ();
                    if (node > 0) win.open_location (node);
                } else if (publish && status == "PENDING") {
                    finish_draft ();
                    win.toast (_("Sent for approval."));
                    win.nav.pop ();
                } else if (status == "CANCELLED") {
                    win.toast (_("The site cancelled the publication (a workflow stopped it)."));
                } else {
                    draft.form = null;
                    win.workspace.store.save ();
                    win.toast (_("Draft saved."));
                }
            } catch (Error e) {
                handle_error.begin (e, publish);
            }
            busy = false;
            save_btn.sensitive = publish_btn.sensitive = true;
        }

        void finish_draft () {
            win.workspace.store.drafts.remove (draft);
            win.workspace.store.save ();
            dirty = false;
            editors.remove_range (0, editors.length);
        }

        async void handle_error (Error e, bool publish) {
            var kind = Failures.kind_of (e);
            var failure = win.workspace.client.last_failure;
            if (kind == FailureKind.NETWORK && !publish) {
                // offline: the save waits and is sent when online (spec 8)
                draft.pending_save = true;
                dirty = true;
                autosave ();
                win.toast (_("Offline. The draft is saved on this device and will be sent when you are online."));
                return;
            }
            if (kind == FailureKind.BAD_INPUT && failure != null && failure.field != null) {
                foreach (var ed in editors.data) if (ed.identifier == failure.field) { ed.show_error (failure.detail); ed.widget ().grab_focus (); }
            }
            if (kind == FailureKind.CONFLICT && publish) {
                var d = new Adw.AlertDialog (_("Someone Published a Newer Version"),
                    _("Reload to see the newer version (your form is kept on this device), or publish yours anyway."));
                d.add_response ("reload", _("_Reload"));
                d.add_response ("anyway", _("Publish _Anyway"));
                d.set_response_appearance ("anyway", Adw.ResponseAppearance.DESTRUCTIVE);
                d.response.connect ((r) => {
                    if (r == "anyway") { published_version = 0; do_save.begin (true); }
                    else { editors.remove_range (0, editors.length); reload (); }
                });
                d.present (win);
                return;
            }
            win.toast (e.message);
        }

        void show_preview () {
            var d = new Adw.Dialog ();
            d.title = _("Preview");
            d.content_width = 760;
            d.content_height = 720;
            var tv = new Adw.ToolbarView ();
            tv.add_top_bar (new Adw.HeaderBar ());
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
            box.margin_top = box.margin_bottom = 24;
            box.margin_start = box.margin_end = 24;
            var h = Ui.label (current_name (), { "title-1" });
            h.accessible_role = Gtk.AccessibleRole.HEADING;
            box.append (h);
            box.append (Ui.label (_("This preview shows the form as it will be sent. The site renders the published page with its own design."), { "caption", "dim-label" }));
            foreach (var ed in editors.data) {
                var val = ed.value ();
                if (ed is GenericEditor || val.strip () == "" && ed.upload () == null) continue;
                if (ed.datatype == "ezstring" && val.strip () == current_name ()) continue;
                box.append (Ui.label (ed.name, { "caption-heading", "dim-label" }));
                if (ed.datatype == "ezxmltext") box.append (new RichTextView (win, val));
                else if (ed.datatype == "ezimage" && ed.upload () != null) {
                    var pic = new Gtk.Picture.for_file (ed.upload ());
                    pic.can_shrink = true;
                    pic.height_request = 240;
                    pic.alternative_text = val;
                    box.append (pic);
                } else box.append (Ui.label (val, { "exp-reading" }));
            }
            var sc = new Gtk.ScrolledWindow ();
            sc.hscrollbar_policy = Gtk.PolicyType.NEVER;
            sc.child = Ui.clamp (box);
            tv.content = sc;
            d.child = tv;
            d.present (win);
        }

        void confirm_discard () {
            var dlg = new Adw.AlertDialog (_("Discard Draft?"), _("The changes of this draft are lost."));
            dlg.add_response ("cancel", _("_Cancel"));
            dlg.add_response ("discard", _("_Discard"));
            dlg.set_response_appearance ("discard", Adw.ResponseAppearance.DESTRUCTIVE);
            dlg.response.connect ((r) => {
                if (r != "discard") return;
                discard.begin ();
            });
            dlg.present (win);
        }

        async void discard () {
            try {
                yield new DraftSaver (win.workspace).discard (draft);
            } catch (Error e) {
                win.toast (e.message);
                return;
            }
            finish_draft ();
            win.nav.pop ();
            win.toast (_("Draft discarded."));
        }
    }

    /** E4: upload images into a folder, with name and alternative text, progress, and a retry queue. */
    public class MediaPage : Page {
        class Item : Object {
            public File file;
            public string mime;
            public Adw.EntryRow name;
            public Adw.EntryRow alt;
            public Adw.SwitchRow decorative;
            public Gtk.ProgressBar progress;
            public Gtk.Label state;
            public bool done;
            public int attempts;
        }

        GenericArray<Item> items = new GenericArray<Item> ();
        int64 folder_id;
        string folder_name = "";
        Adw.ActionRow folder_row;
        Gtk.Box list_box;
        Gtk.Button upload_btn;
        const int[] BACKOFF = { 5, 30, 120, 600 };

        public MediaPage (Window win) {
            base (win, Destination.MEDIA.title (), "media");
            folder_id = win.config.default_parent_location_id > 0 ? win.config.default_parent_location_id : win.workspace.store.last_media_parent;
            var add = new Gtk.Button.from_icon_name ("list-add-symbolic");
            add.tooltip_text = _("Add Images");
            add.update_property (Gtk.AccessibleProperty.LABEL, _("Add Images"), -1);
            add.clicked.connect (() => pick_images.begin ());
            header.pack_start (add);
            upload_btn = new Gtk.Button.with_mnemonic (_("_Upload"));
            upload_btn.add_css_class ("suggested-action");
            upload_btn.clicked.connect (() => upload_all.begin ());
            header.pack_end (upload_btn);
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.margin_top = 12; box.margin_bottom = 24; box.margin_start = 12; box.margin_end = 12;
            var flb = new Gtk.ListBox ();
            flb.add_css_class ("boxed-list");
            flb.selection_mode = Gtk.SelectionMode.NONE;
            folder_row = new Adw.ActionRow ();
            folder_row.title = _("Folder");
            folder_row.activatable = true;
            folder_row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
            folder_row.activated.connect (() => {
                var p = new LocationPicker (win, _("Folder"));
                p.picked.connect ((id, name) => { folder_id = id; folder_name = name; win.workspace.store.last_media_parent = id; win.workspace.store.save (); update_folder (); });
                p.present (win);
            });
            flb.append (folder_row);
            box.append (flb);
            list_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.append (list_box);
            var s = new Gtk.ScrolledWindow ();
            s.hscrollbar_policy = Gtk.PolicyType.NEVER;
            s.child = Ui.clamp (box, 900);
            set_body (s);
            update_folder ();
        }

        public override void reload () {
            if (items.length == 0) {
                var b = new Gtk.Button.with_mnemonic (_("_Add Images…"));
                b.add_css_class ("pill");
                b.add_css_class ("suggested-action");
                b.halign = Gtk.Align.CENTER;
                b.clicked.connect (() => pick_images.begin ());
                show_status ("image-x-generic-symbolic", _("Upload Images"), _("Choose images from your files. Each one gets a name and a description for people who cannot see it."), b);
            }
        }

        void update_folder () {
            folder_row.subtitle = folder_id > 0 ? (folder_name != "" ? Markup.escape_text (folder_name) : "#%lld".printf (folder_id)) : _("Choose a folder");
            upload_btn.sensitive = folder_id > 0 && items.length > 0;
        }

        async void pick_images () {
            var dlg = new Gtk.FileDialog ();
            dlg.title = _("Add Images");
            var f = new Gtk.FileFilter ();
            f.name = _("Images");
            f.add_mime_type ("image/*");
            var filters = new ListStore (typeof (Gtk.FileFilter));
            filters.append (f);
            dlg.filters = filters;
            try {
                var files = yield dlg.open_multiple (win, null);
                for (uint i = 0; i < files.get_n_items (); i++) add_item ((File) files.get_item (i));
                stack.visible_child_name = "body";
                update_folder ();
            } catch (Error e) {
            }
        }

        void add_item (File file) {
            var it = new Item ();
            it.file = file;
            try {
                var info = file.query_info ("standard::content-type", FileQueryInfoFlags.NONE);
                it.mime = ContentType.get_mime_type (info.get_content_type ()) ?? "image/jpeg";
            } catch (Error e) {
                it.mime = "image/jpeg";
            }
            var group = new Gtk.ListBox ();
            group.add_css_class ("boxed-list");
            group.selection_mode = Gtk.SelectionMode.NONE;
            var head = new Adw.ActionRow ();
            head.title = Markup.escape_text (file.get_basename ());
            var pic = new Gtk.Picture.for_file (file);
            pic.set_size_request (64, 64);
            pic.content_fit = Gtk.ContentFit.COVER;
            pic.accessible_role = Gtk.AccessibleRole.PRESENTATION;
            head.add_prefix (pic);
            it.state = new Gtk.Label ("");
            it.state.add_css_class ("dim-label");
            head.add_suffix (it.state);
            var rm = new Gtk.Button.from_icon_name ("list-remove-symbolic");
            rm.add_css_class ("flat");
            rm.valign = Gtk.Align.CENTER;
            rm.tooltip_text = _("Remove");
            head.add_suffix (rm);
            group.append (head);
            it.name = new Adw.EntryRow ();
            it.name.title = _("Name");
            var base_name = file.get_basename ();
            var dot = base_name.last_index_of_char ('.');
            it.name.text = dot > 0 ? base_name.substring (0, dot) : base_name;
            group.append (it.name);
            it.alt = new Adw.EntryRow ();
            it.alt.title = win.config.require_alt_text ? _("Alternative Text (required)") : _("Alternative Text");
            group.append (it.alt);
            it.decorative = new Adw.SwitchRow ();
            it.decorative.title = _("Decorative");
            it.decorative.subtitle = _("The image adds no information; screen readers skip it");
            it.decorative.notify["active"].connect (() => it.alt.sensitive = !it.decorative.active);
            group.append (it.decorative);
            it.progress = new Gtk.ProgressBar ();
            it.progress.visible = false;
            it.progress.update_property (Gtk.AccessibleProperty.LABEL, _("Upload progress of %s").printf (file.get_basename ()), -1);
            var holder = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            holder.append (group);
            holder.append (it.progress);
            rm.clicked.connect (() => { items.remove (it); list_box.remove (holder); update_folder (); });
            list_box.append (holder);
            items.add (it);
        }

        async void upload_all () {
            if (folder_id <= 0) { win.toast (_("Choose a folder first.")); return; }
            foreach (var it in items.data) {
                if (it.done) continue;
                if (win.config.require_alt_text && !it.decorative.active && it.alt.text.strip () == "") {
                    it.alt.add_css_class ("error");
                    it.alt.grab_focus ();
                    win.toast (_("Describe each image, or mark it as decorative."));
                    return;
                }
                it.alt.remove_css_class ("error");
            }
            upload_btn.sensitive = false;
            int ok = 0;
            foreach (var it in items.data) {
                if (it.done) continue;
                if (yield upload (it)) ok++;
            }
            upload_btn.sensitive = true;
            if (ok > 0) win.toast (ngettext ("%d image uploaded.", "%d images uploaded.", ok).printf (ok));
        }

        async bool upload (Item it) {
            it.progress.visible = true;
            it.progress.fraction = 0;
            it.state.label = _("Uploading…");
            var v = new Json.Object ();
            v.set_null_member ("file");
            v.set_int_member ("parentId", folder_id);
            v.set_string_member ("name", it.name.text.strip () != "" ? it.name.text.strip () : it.file.get_basename ());
            v.set_string_member ("alt", it.decorative.active ? "" : it.alt.text.strip ());
            v.set_boolean_member ("publish", true);
            try {
                var data = yield win.workspace.client.graphql_upload (Documents.get ("media.graphql"), "UploadImage", v,
                    { "variables.file" }, { it.file }, { it.mime }, (f) => { it.progress.fraction = f; });
                var r = data.get_object_member ("uploadImage");
                it.done = true;
                it.state.label = Ui.str (r, "status").up () == "PENDING" ? _("Sent for approval") : _("Uploaded");
                it.progress.visible = false;
                return true;
            } catch (Error e) {
                it.attempts++;
                it.progress.visible = false;
                if (Failures.kind_of (e) == FailureKind.NETWORK && it.attempts <= BACKOFF.length) {
                    var wait = BACKOFF[it.attempts - 1];
                    it.state.label = _("Waiting to retry");
                    Timeout.add_seconds (wait, () => { upload.begin (it); return false; });
                } else {
                    it.state.label = _("Failed");
                    win.toast (e.message);
                }
                return false;
            }
        }
    }
}
