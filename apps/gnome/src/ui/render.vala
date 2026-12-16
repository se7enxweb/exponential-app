// SPDX-License-Identifier: GPL-2.0-or-later
// Renderers of the field values of the core contract (spec 4 R3, spec 10): native widgets for rich text, images,
// files, media, relations, links, dates, locations and keywords.

namespace Exp {

    /** Rich text as native widgets: one label per block, lists, quotes, code, tables, images. */
    public class RichTextView : Gtk.Box {
        weak Window win;

        public RichTextView (Window win, string? html) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
            this.win = win;
            add_css_class ("exp-richtext");
            // keep the array: iterating .data of a temporary would read freed memory
            var blocks = RichText.parse (html);
            foreach (var b in blocks.data) append (block (b));
        }

        Gtk.Label text_label (RichText.Block b, string[] classes) {
            var l = new Gtk.Label (null);
            l.use_markup = true;
            l.label = b.markup ();
            l.xalign = 0;
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            l.selectable = true;
            foreach (var c in classes) l.add_css_class (c);
            l.activate_link.connect ((uri) => {
                win.open_link (uri);
                return true;
            });
            return l;
        }

        Gtk.Widget block (RichText.Block b) {
            Gtk.Widget w;
            switch (b.kind) {
            case RichText.BlockKind.HEADING:
                var l = text_label (b, { b.level <= 2 ? "title-2" : (b.level == 3 ? "title-3" : "title-4") });
                l.accessible_role = Gtk.AccessibleRole.HEADING;
                l.margin_top = 8;
                w = l;
                break;
            case RichText.BlockKind.LIST_ITEM:
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                row.margin_start = 12 + 20 * (b.level - 1);
                var bullet = new Gtk.Label (b.ordered ? "%d.".printf (b.number) : "•");
                bullet.valign = Gtk.Align.START;
                bullet.add_css_class ("exp-reading");
                bullet.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                row.append (bullet);
                var tl = text_label (b, { "exp-reading" });
                tl.hexpand = true;
                row.append (tl);
                row.accessible_role = Gtk.AccessibleRole.LIST_ITEM;
                w = row;
                break;
            case RichText.BlockKind.PRE:
                var pl = text_label (b, { "monospace", "exp-pre" });
                pl.wrap = false;
                var sc = new Gtk.ScrolledWindow ();
                sc.vscrollbar_policy = Gtk.PolicyType.NEVER;
                sc.propagate_natural_height = true;
                sc.child = pl;
                sc.add_css_class ("card");
                w = sc;
                break;
            case RichText.BlockKind.RULE:
                w = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
                break;
            case RichText.BlockKind.IMAGE:
                var pic = new Gtk.Picture ();
                pic.can_shrink = true;
                pic.content_fit = Gtk.ContentFit.CONTAIN;
                pic.height_request = 160;
                if (b.alt != null && b.alt != "") pic.alternative_text = b.alt;
                else pic.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                var src = b.src ?? "";
                if (src.has_prefix ("/") && win.workspace.client != null) src = win.workspace.client.base_url () + src;
                Images.get_default ().load (src, pic);
                w = pic;
                break;
            case RichText.BlockKind.CAPTION:
                w = text_label (b, { "caption", "dim-label" });
                break;
            case RichText.BlockKind.TABLE:
                var grid = new Gtk.Grid ();
                grid.column_spacing = 16;
                grid.row_spacing = 6;
                grid.margin_top = grid.margin_bottom = 6;
                grid.margin_start = grid.margin_end = 6;
                for (int r = 0; r < b.rows.length; r++) {
                    var cells = b.rows[r];
                    for (int c = 0; c < cells.length; c++) {
                        var cl = Ui.label (cells[c], r == 0 && b.header_row ? new string[] { "heading" } : new string[] {}, false);
                        cl.selectable = true;
                        grid.attach (cl, c, r);
                    }
                }
                grid.accessible_role = Gtk.AccessibleRole.GRID;
                var tsc = new Gtk.ScrolledWindow ();
                tsc.vscrollbar_policy = Gtk.PolicyType.NEVER;
                tsc.propagate_natural_height = true;
                tsc.child = grid;
                tsc.add_css_class ("card");
                w = tsc;
                break;
            default:
                w = text_label (b, { "exp-reading" });
                break;
            }
            if (b.quote_depth > 0 && b.kind != RichText.BlockKind.TABLE) {
                var q = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
                q.add_css_class ("exp-quote");
                q.margin_start = 12 * (b.quote_depth - 1);
                w.hexpand = true;
                q.append (w);
                return q;
            }
            return w;
        }
    }

    /** All images of an object, one after the other, with fit / original size (spec R3, S on Linux). */
    public class ImageViewer : Adw.Dialog {
        Adw.Carousel carousel;
        bool original = false;

        public ImageViewer (GenericArray<string> urls, GenericArray<string?> alts, int start) {
            title = _("Images");
            content_width = 900;
            content_height = 700;
            var tv = new Adw.ToolbarView ();
            var hb = new Adw.HeaderBar ();
            var zoom = new Gtk.ToggleButton ();
            zoom.icon_name = "zoom-original-symbolic";
            zoom.tooltip_text = _("Original Size");
            zoom.update_property (Gtk.AccessibleProperty.LABEL, _("Original Size"), -1);
            hb.pack_start (zoom);
            tv.add_top_bar (hb);
            carousel = new Adw.Carousel ();
            carousel.allow_scroll_wheel = false;
            carousel.vexpand = true;
            for (int i = 0; i < urls.length; i++) {
                var pic = new Gtk.Picture ();
                pic.can_shrink = true;
                pic.content_fit = Gtk.ContentFit.CONTAIN;
                if (alts[i] != null && alts[i] != "") pic.alternative_text = alts[i];
                Images.get_default ().load (urls[i], pic);
                var sc = new Gtk.ScrolledWindow ();
                sc.hexpand = sc.vexpand = true;
                sc.child = pic;
                carousel.append (sc);
            }
            zoom.toggled.connect (() => {
                original = zoom.active;
                for (uint i = 0; i < carousel.n_pages; i++) {
                    var sc = (Gtk.ScrolledWindow) carousel.get_nth_page (i);
                    var pic = (Gtk.Picture) ((Gtk.Viewport) sc.child).child;
                    pic.can_shrink = !original;
                }
            });
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.append (carousel);
            if (urls.length > 1) {
                var dots = new Adw.CarouselIndicatorDots ();
                dots.carousel = carousel;
                box.append (dots);
            }
            tv.content = box;
            child = tv;
            if (start > 0 && start < urls.length) Idle.add (() => { carousel.scroll_to (carousel.get_nth_page (start), false); return false; });
        }
    }

    public class FieldRenderer : Object {
        weak Window win;
        public GenericArray<string> image_urls = new GenericArray<string> ();
        public GenericArray<string?> image_alts = new GenericArray<string?> ();

        public FieldRenderer (Window win) {
            this.win = win;
        }

        static bool empty (Json.Node? v) {
            if (v == null || v.is_null ()) return true;
            if (v.get_node_type () == Json.NodeType.ARRAY) return v.get_array ().get_length () == 0;
            if (v.get_node_type () == Json.NodeType.VALUE && v.get_value_type () == typeof (string)) return v.get_string ().strip () == "";
            if (v.get_node_type () == Json.NodeType.OBJECT) {
                var o = v.get_object ();
                if (o.has_member ("html") && (o.get_member ("html").is_null () || o.get_string_member ("html").strip () == "")
                    && (!o.has_member ("text") || o.get_member ("text").is_null () || o.get_string_member ("text").strip () == "")) return true;
                if (o.has_member ("variations") && (!o.has_member ("url") || o.get_member ("url").is_null ())) return true;
            }
            return false;
        }

        /** A field with its name above it; null when it has no value or is hidden. */
        public Gtk.Widget? field (string? name, string? datatype, Json.Node? value, bool title_field) {
            if (datatype == "ezuser" || datatype == "ezpassword" || empty (value)) return null;
            var w = render (datatype, value);
            if (w == null) return null;
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            if (name != null && !title_field && !(w is RichTextView) && datatype != "ezimage") {
                var h = Ui.label (name, { "caption-heading", "dim-label" });
                box.append (h);
                box.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
            }
            box.append (w);
            return box;
        }

        Gtk.Widget? render (string? datatype, Json.Node v) {
            var dt = datatype ?? guess (v);
            switch (dt) {
            case "ezxmltext":
            case "ezrichtext":
                var o = v.get_object ();
                var html = o.has_member ("html") && !o.get_member ("html").is_null () ? o.get_string_member ("html") : null;
                if (html == null && o.has_member ("text") && !o.get_member ("text").is_null ()) html = "<p>" + Markup.escape_text (o.get_string_member ("text")) + "</p>";
                return new RichTextView (win, html);
            case "ezimage":
                return image (v.get_object ());
            case "ezbinaryfile":
            case "ezmedia":
                return file (v.get_object (), dt == "ezmedia");
            case "ezobjectrelation":
            case "ezobjectrelationlist":
                return relations (v);
            case "ezurl":
                return link (v.get_object ());
            case "ezboolean":
                return Ui.label (v.get_node_type () == Json.NodeType.VALUE && (v.get_value_type () == typeof (bool) ? v.get_boolean () : v.get_string () == "1") ? _("Yes") : _("No"));
            case "ezdate":
                return Ui.label (Format.date (v.get_string ()));
            case "ezdatetime":
                return Ui.label (Format.date_time (v.get_string ()));
            case "ezemail":
                var e = v.get_string ();
                var lb = new Gtk.LinkButton.with_label ("mailto:" + e, e);
                lb.halign = Gtk.Align.START;
                return lb;
            case "ezkeyword":
                return chips (v);
            case "eztags":
                return chips (v);
            case "ezgmaplocation":
                return map (v.get_object ());
            default:
                return generic (v);
            }
        }

        static string guess (Json.Node v) {
            if (v.get_node_type () == Json.NodeType.OBJECT) {
                var o = v.get_object ();
                if (o.has_member ("html")) return "ezxmltext";
                if (o.has_member ("variations")) return "ezimage";
                if (o.has_member ("fileName")) return "ezbinaryfile";
                if (o.has_member ("latitude")) return "ezgmaplocation";
                if (o.has_member ("classIdentifier")) return "ezobjectrelation";
            }
            if (v.get_node_type () == Json.NodeType.ARRAY && v.get_array ().get_length () > 0) {
                var first = v.get_array ().get_element (0);
                if (first.get_node_type () == Json.NodeType.OBJECT && first.get_object ().has_member ("classIdentifier")) return "ezobjectrelationlist";
            }
            return "";
        }

        Gtk.Widget? image (Json.Object o) {
            var url = Ui.image_url (o, win.config.image_alias);
            if (url == null) return null;
            var full = Ui.image_url (o, "original") ?? url;
            var alt = o.has_member ("alt") && !o.get_member ("alt").is_null () ? o.get_string_member ("alt") : null;
            var index = (int) image_urls.length;
            image_urls.add (full);
            image_alts.add (alt);
            var pic = new Gtk.Picture ();
            pic.can_shrink = true;
            pic.content_fit = Gtk.ContentFit.COVER;
            var w = o.has_member ("width") && !o.get_member ("width").is_null () ? o.get_int_member ("width") : 4;
            var h = o.has_member ("height") && !o.get_member ("height").is_null () ? o.get_int_member ("height") : 3;
            pic.height_request = (int) (360.0 * h / double.max (1, w)).clamp (120, 420);
            if (alt != null && alt != "") pic.alternative_text = alt;
            else pic.accessible_role = Gtk.AccessibleRole.PRESENTATION;
            Images.get_default ().load (url, pic);
            var btn = new Gtk.Button ();
            btn.child = pic;
            btn.add_css_class ("flat");
            btn.add_css_class ("exp-image");
            btn.overflow = Gtk.Overflow.HIDDEN;
            btn.tooltip_text = _("View Image");
            btn.update_property (Gtk.AccessibleProperty.LABEL, alt != null && alt != "" ? alt : _("View Image"), -1);
            btn.clicked.connect (() => new ImageViewer (image_urls, image_alts, index).present (win));
            return btn;
        }

        Gtk.Widget? file (Json.Object o, bool media) {
            var url = o.has_member ("url") && !o.get_member ("url").is_null () ? o.get_string_member ("url") : null;
            if (url == null) return null;
            var mime = o.get_string_member_with_default ("mimeType", "");
            if (media && (mime.has_prefix ("video/") || mime.has_prefix ("audio/"))) {
                var video = new Gtk.Video.for_file (File.new_for_uri (url));
                video.autoplay = false;
                video.height_request = mime.has_prefix ("audio/") ? 60 : 300;
                return video;
            }
            var row = new Adw.ActionRow ();
            row.title = o.get_string_member_with_default ("fileName", _("File"));
            var size = o.has_member ("size") && !o.get_member ("size").is_null () ? o.get_int_member ("size") : 0;
            row.subtitle = size > 0 ? "%s · %s".printf (mime, Format.size (size)) : mime;
            row.add_prefix (new Gtk.Image.from_icon_name ("text-x-generic-symbolic"));
            var open = new Gtk.Button.from_icon_name ("document-open-symbolic");
            open.valign = Gtk.Align.CENTER;
            open.add_css_class ("flat");
            open.tooltip_text = _("Open");
            open.update_property (Gtk.AccessibleProperty.LABEL, _("Open %s").printf (row.title), -1);
            open.clicked.connect (() => win.open_uri (url));
            row.add_suffix (open);
            row.activatable_widget = open;
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            lb.append (row);
            return lb;
        }

        Gtk.Widget? relations (Json.Node v) {
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            Json.Node[] items = {};
            if (v.get_node_type () == Json.NodeType.ARRAY) foreach (var e in v.get_array ().get_elements ()) items += e;
            else items += v;
            int n = 0;
            foreach (var e in items) {
                if (e.get_node_type () != Json.NodeType.OBJECT) continue;
                var o = e.get_object ();
                var row = new Adw.ActionRow ();
                row.title = Markup.escape_text (Ui.str (o, "name"));
                row.subtitle = Ui.str (o, "classIdentifier");
                row.activatable = true;
                row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
                var id = Ui.num (o, "id");
                var loc = Ui.num (o, "mainLocationId");
                row.activated.connect (() => { if (loc > 0) win.open_location (loc); else win.open_content (id); });
                lb.append (row);
                n++;
            }
            return n > 0 ? lb : null;
        }

        Gtk.Widget? link (Json.Object o) {
            var url = Ui.str (o, "url");
            if (url == "") return null;
            var text = Ui.str (o, "text");
            var lb = new Gtk.LinkButton.with_label (url, text != "" ? text : url);
            lb.halign = Gtk.Align.START;
            lb.activate_link.connect (() => { win.open_link (url); return true; });
            return lb;
        }

        Gtk.Widget? chips (Json.Node v) {
            string[] words = {};
            if (v.get_node_type () == Json.NodeType.ARRAY) {
                foreach (var e in v.get_array ().get_elements ()) {
                    if (e.get_node_type () == Json.NodeType.VALUE) words += e.get_string ();
                    else if (e.get_node_type () == Json.NodeType.OBJECT) {
                        var w = Ui.str (e.get_object (), "keyword", Ui.str (e.get_object (), "name"));
                        if (w != "") words += w;
                    }
                }
            } else if (v.get_node_type () == Json.NodeType.VALUE) {
                words = FieldValue.split_keywords (v.get_string ());
            }
            if (words.length == 0) return null;
            var flow = new Gtk.FlowBox ();
            flow.selection_mode = Gtk.SelectionMode.NONE;
            flow.max_children_per_line = 30;
            flow.row_spacing = flow.column_spacing = 6;
            foreach (var w in words) {
                var b = new Gtk.Button.with_label (w);
                b.add_css_class ("pill");
                b.add_css_class ("exp-chip");
                b.tooltip_text = _("Search for “%s”").printf (w);
                b.clicked.connect (() => win.navigate (Route.parse ("/search?q=" + Uri.escape_string (w, null, false))));
                flow.append (b);
            }
            return flow;
        }

        Gtk.Widget? map (Json.Object o) {
            var lat = o.has_member ("latitude") ? o.get_double_member ("latitude") : 0;
            var lon = o.has_member ("longitude") ? o.get_double_member ("longitude") : 0;
            var address = Ui.str (o, "address");
            var row = new Adw.ActionRow ();
            row.title = address != "" ? Markup.escape_text (address) : "%.5f, %.5f".printf (lat, lon);
            row.subtitle = "%.5f, %.5f".printf (lat, lon);
            row.add_prefix (new Gtk.Image.from_icon_name ("mark-location-symbolic"));
            var open = new Gtk.Button.with_label (_("Open in Maps"));
            open.valign = Gtk.Align.CENTER;
            var geo = "geo:%s,%s".printf (lat.to_string (), lon.to_string ());
            open.clicked.connect (() => win.open_uri (geo));
            row.add_suffix (open);
            var lb = new Gtk.ListBox ();
            lb.add_css_class ("boxed-list");
            lb.selection_mode = Gtk.SelectionMode.NONE;
            lb.append (row);
            return lb;
        }

        Gtk.Widget? generic (Json.Node v) {
            if (v.get_node_type () == Json.NodeType.VALUE) {
                var t = v.get_value_type () == typeof (string) ? v.get_string () : Ui.str (wrap (v), "v");
                if (t.strip () == "") return null;
                var l = Ui.label (t, { "exp-reading" });
                l.selectable = true;
                return l;
            }
            if (v.get_node_type () == Json.NodeType.ARRAY) {
                string[] names = {};
                foreach (var e in v.get_array ().get_elements ()) {
                    if (e.get_node_type () == Json.NodeType.VALUE) names += Ui.str (wrap (e), "v");
                    else if (e.get_node_type () == Json.NodeType.OBJECT) {
                        var n = Ui.str (e.get_object (), "name", Ui.str (e.get_object (), "text"));
                        if (n != "") names += n;
                    }
                }
                return names.length > 0 ? Ui.label (string.joinv (", ", names)) : null;
            }
            if (v.get_node_type () == Json.NodeType.OBJECT) {
                var o = v.get_object ();
                foreach (var k in new string[] { "text", "name", "value", "formatted", "price" }) {
                    var t = Ui.str (o, k);
                    if (t != "") return Ui.label (t);
                }
            }
            return null;
        }

        static Json.Object wrap (Json.Node v) {
            var o = new Json.Object ();
            o.set_member ("v", v.copy ());
            return o;
        }
    }
}
