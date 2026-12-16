// SPDX-License-Identifier: GPL-2.0-or-later
// The rich text field editor (spec 9, ezxmltext): paragraphs, headings 2-4, bold, italic, links, bulleted and
// numbered lists, quotes. The text is written as simple HTML (FieldInput format HTML); pasting inserts plain text.

namespace Exp {

    public class RichTextEditor : FieldEditor {
        Gtk.TextView view;
        Gtk.TextBuffer buffer;
        Gtk.Box box;
        const string[] BLOCK_TAGS = { "h2", "h3", "h4", "ul", "ol", "quote" };
        int link_counter = 0;
        HashTable<string, string> links = new HashTable<string, string> (str_hash, str_equal);

        public RichTextEditor (string identifier, string name, bool required, string? description) {
            init (identifier, name, "ezxmltext", required, description);
            box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.add_css_class ("exp-field");
            var l = Ui.label (title (), { "heading" });
            box.append (l);
            var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
            bar.add_css_class ("toolbar");
            bar.update_property (Gtk.AccessibleProperty.LABEL, _("Formatting"), -1);
            view = new Gtk.TextView ();
            buffer = view.buffer;
            buffer.create_tag ("bold", "weight", Pango.Weight.BOLD);
            buffer.create_tag ("italic", "style", Pango.Style.ITALIC);
            buffer.create_tag ("h2", "scale", 1.6, "weight", Pango.Weight.BOLD);
            buffer.create_tag ("h3", "scale", 1.35, "weight", Pango.Weight.BOLD);
            buffer.create_tag ("h4", "scale", 1.15, "weight", Pango.Weight.BOLD);
            buffer.create_tag ("ul", "left-margin", 28, "indent", -14);
            buffer.create_tag ("ol", "left-margin", 28, "indent", -14);
            buffer.create_tag ("quote", "left-margin", 24, "style", Pango.Style.ITALIC);
            bar.append (button ("format-text-bold-symbolic", _("Bold"), () => toggle_inline ("bold")));
            bar.append (button ("format-text-italic-symbolic", _("Italic"), () => toggle_inline ("italic")));
            bar.append (button ("insert-link-symbolic", _("Link"), () => ask_link ()));
            bar.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
            var para = new Gtk.DropDown (new Gtk.StringList ({ _("Paragraph"), _("Heading 2"), _("Heading 3"), _("Heading 4") }), null);
            para.tooltip_text = _("Paragraph Style");
            para.update_property (Gtk.AccessibleProperty.LABEL, _("Paragraph Style"), -1);
            para.notify["selected"].connect (() => {
                string? tag = para.selected == 1 ? "h2" : (para.selected == 2 ? "h3" : (para.selected == 3 ? "h4" : null));
                set_block (tag, { "h2", "h3", "h4" });
            });
            bar.append (para);
            bar.append (button ("view-list-bullet-symbolic", _("Bulleted List"), () => toggle_block ("ul")));
            bar.append (button ("view-list-ordered-symbolic", _("Numbered List"), () => toggle_block ("ol")));
            bar.append (button ("format-indent-more-symbolic", _("Quote"), () => toggle_block ("quote")));
            box.append (bar);
            view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
            view.top_margin = view.bottom_margin = view.left_margin = view.right_margin = 12;
            view.height_request = 220;
            view.add_css_class ("card");
            view.update_relation (Gtk.AccessibleRelation.LABELLED_BY, l, null, -1);
            buffer.changed.connect (() => { show_error (null); changed (); });
            var keys = new Gtk.ShortcutController ();
            keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>b"), new Gtk.CallbackAction (() => { toggle_inline ("bold"); return true; })));
            keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>i"), new Gtk.CallbackAction (() => { toggle_inline ("italic"); return true; })));
            keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>k"), new Gtk.CallbackAction (() => { ask_link (); return true; })));
            view.add_controller (keys);
            box.append (view);
            if (description != null && description != "") box.append (Ui.label (description, { "caption", "dim-label" }));
        }

        delegate void Act ();

        Gtk.Button button (string icon, string label, owned Act act) {
            var b = new Gtk.Button.from_icon_name (icon);
            b.add_css_class ("flat");
            b.tooltip_text = label;
            b.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            b.clicked.connect (() => { act (); view.grab_focus (); });
            return b;
        }

        void toggle_inline (string tag) {
            Gtk.TextIter a, b;
            if (!buffer.get_selection_bounds (out a, out b)) return;
            var t = buffer.tag_table.lookup (tag);
            if (a.has_tag (t)) buffer.remove_tag (t, a, b); else buffer.apply_tag (t, a, b);
        }

        void lines (out Gtk.TextIter a, out Gtk.TextIter b) {
            buffer.get_selection_bounds (out a, out b);
            a.set_line_offset (0);
            if (!b.ends_line ()) b.forward_to_line_end ();
        }

        void set_block (string? tag, string[] group) {
            Gtk.TextIter a, b;
            lines (out a, out b);
            foreach (var g in group) buffer.remove_tag_by_name (g, a, b);
            foreach (var g in BLOCK_TAGS) if (tag != null && g != tag) buffer.remove_tag_by_name (g, a, b);
            if (tag != null) buffer.apply_tag_by_name (tag, a, b);
        }

        void toggle_block (string tag) {
            Gtk.TextIter a, b;
            lines (out a, out b);
            var on = a.has_tag (buffer.tag_table.lookup (tag));
            set_block (on ? null : tag, BLOCK_TAGS);
        }

        void ask_link () {
            Gtk.TextIter a, b;
            if (!buffer.get_selection_bounds (out a, out b)) {
                show_error (_("Select the text of the link first."));
                return;
            }
            var d = new Adw.AlertDialog (_("Link"), null);
            var entry = new Gtk.Entry ();
            entry.placeholder_text = "https://";
            entry.input_purpose = Gtk.InputPurpose.URL;
            entry.update_property (Gtk.AccessibleProperty.LABEL, _("Address"), -1);
            entry.activates_default = true;
            d.extra_child = entry;
            d.add_response ("cancel", _("_Cancel"));
            d.add_response ("remove", _("_Remove Link"));
            d.add_response ("ok", _("_Apply"));
            d.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
            d.default_response = "ok";
            var ma = buffer.create_mark (null, a, true);
            var mb = buffer.create_mark (null, b, false);
            d.response.connect ((r) => {
                Gtk.TextIter x, y;
                buffer.get_iter_at_mark (out x, ma);
                buffer.get_iter_at_mark (out y, mb);
                remove_links (x, y);
                if (r == "ok") {
                    var url = FieldValue.url (entry.text, "");
                    if (url == null || url == "") { show_error (_("Enter an address that starts with https://, http://, mailto: or tel:.")); return; }
                    var name = "link%d".printf (++link_counter);
                    links.insert (name, url);
                    var tag = buffer.create_tag (name, "underline", Pango.Underline.SINGLE, "foreground", "#1F5FD6");
                    buffer.apply_tag (tag, x, y);
                }
                buffer.delete_mark (ma);
                buffer.delete_mark (mb);
            });
            d.present (view);
        }

        void remove_links (Gtk.TextIter a, Gtk.TextIter b) {
            links.foreach ((k, v) => buffer.remove_tag_by_name (k, a, b));
        }

        public override Gtk.Widget widget () { return box; }
        public override string? format () { return "HTML"; }

        /** The buffer as simple HTML. */
        public override string value () {
            var html = new StringBuilder ();
            string? open_list = null;
            Gtk.TextIter line;
            buffer.get_start_iter (out line);
            while (true) {
                var end = line;
                if (!end.ends_line ()) end.forward_to_line_end ();
                var block = "p";
                foreach (var t in BLOCK_TAGS) if (line.has_tag (buffer.tag_table.lookup (t))) { block = t; break; }
                var inner = inline_html (line, end);
                var list = block == "ul" || block == "ol" ? block : null;
                if (open_list != null && open_list != list) { html.append ("</%s>".printf (open_list)); open_list = null; }
                if (inner.strip () != "") {
                    if (list != null) {
                        if (open_list == null) { html.append ("<%s>".printf (list)); open_list = list; }
                        html.append ("<li>%s</li>".printf (inner));
                    } else if (block == "quote") {
                        html.append ("<blockquote><p>%s</p></blockquote>".printf (inner));
                    } else {
                        html.append ("<%s>%s</%s>".printf (block, inner, block));
                    }
                }
                if (!line.forward_line ()) break;
            }
            if (open_list != null) html.append ("</%s>".printf (open_list));
            return html.str;
        }

        string inline_html (Gtk.TextIter start, Gtk.TextIter end) {
            var sb = new StringBuilder ();
            var it = start;
            while (it.compare (end) < 0) {
                var next = it;
                if (!next.forward_to_tag_toggle (null) || next.compare (end) > 0) next = end;
                var text = Markup.escape_text (buffer.get_text (it, next, false));
                string? href = null;
                foreach (var t in it.get_tags ()) {
                    var n = t.name;
                    if (n != null && links.contains (n)) href = links.lookup (n);
                }
                if (it.has_tag (buffer.tag_table.lookup ("italic"))) text = "<em>" + text + "</em>";
                if (it.has_tag (buffer.tag_table.lookup ("bold"))) text = "<strong>" + text + "</strong>";
                if (href != null) text = "<a href=\"" + Markup.escape_text (href) + "\">" + text + "</a>";
                sb.append (text);
                it = next;
            }
            return sb.str;
        }

        /** Loads HTML (or the stored text of the field) into the editor. */
        public override void set_value (string? v) {
            buffer.text = "";
            if (v == null || v.strip () == "") return;
            var html = v.strip ().has_prefix ("<") ? v : "<p>" + Markup.escape_text (v) + "</p>";
            var blocks = RichText.parse (html);
            Gtk.TextIter it;
            bool first = true;
            foreach (var b in blocks.data) {
                if (b.kind == RichText.BlockKind.IMAGE || b.kind == RichText.BlockKind.RULE || b.kind == RichText.BlockKind.TABLE) continue;
                buffer.get_end_iter (out it);
                if (!first) buffer.insert (ref it, "\n", -1);
                first = false;
                buffer.get_end_iter (out it);
                var line_start = buffer.create_mark (null, it, true);
                foreach (var s in b.spans.data) {
                    buffer.get_end_iter (out it);
                    var text = s.text.replace ("\n", " ");
                    string[] tags = {};
                    if (s.bold) tags += "bold";
                    if (s.italic) tags += "italic";
                    if (s.href != null) {
                        var name = "link%d".printf (++link_counter);
                        links.insert (name, s.href);
                        buffer.create_tag (name, "underline", Pango.Underline.SINGLE, "foreground", "#1F5FD6");
                        tags += name;
                    }
                    var so = it.get_offset ();
                    buffer.insert (ref it, text, -1);
                    Gtk.TextIter a, e;
                    buffer.get_iter_at_offset (out a, so);
                    buffer.get_end_iter (out e);
                    foreach (var t in tags) buffer.apply_tag_by_name (t, a, e);
                }
                string? block = null;
                if (b.kind == RichText.BlockKind.HEADING) block = b.level <= 2 ? "h2" : (b.level == 3 ? "h3" : "h4");
                else if (b.kind == RichText.BlockKind.LIST_ITEM) block = b.ordered ? "ol" : "ul";
                else if (b.quote_depth > 0) block = "quote";
                if (block != null) {
                    Gtk.TextIter a, e;
                    buffer.get_iter_at_mark (out a, line_start);
                    buffer.get_end_iter (out e);
                    buffer.apply_tag_by_name (block, a, e);
                }
                buffer.delete_mark (line_start);
            }
        }
    }
}
