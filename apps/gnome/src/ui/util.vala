// SPDX-License-Identifier: GPL-2.0-or-later
// Small helpers of the user interface: images with a disk cache, dates and sizes in the user's locale.

namespace Exp {

    public class Images : Object {
        static Images? instance = null;
        Soup.Session http;
        string dir;
        HashTable<string, Gdk.Texture> memory = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
        Queue<string> order = new Queue<string> ();
        HashTable<string, GenericArray<SourceFuncWrapper>> waiting = new HashTable<string, GenericArray<SourceFuncWrapper>> (str_hash, str_equal);
        public bool data_saver = false;
        public int64 limit_bytes = 150 * 1024 * 1024;

        /** A picture waiting for its image; a real weak reference, the picture may be gone when the image arrives. */
        class SourceFuncWrapper {
            WeakRef picture;
            public SourceFuncWrapper (Gtk.Picture? p) { picture = WeakRef (p); }
            public Gtk.Picture? get () { return (Gtk.Picture?) picture.get (); }
        }

        public static Images get_default () {
            return instance;
        }

        public static void init (Soup.Session http, string app_id) {
            instance = new Images ();
            instance.http = http;
            instance.dir = Path.build_filename (Environment.get_user_cache_dir (), app_id, "images");
            DirUtils.create_with_parents (instance.dir, 0700);
            instance.trim.begin ();
        }

        string file_for (string url) {
            return Path.build_filename (dir, Checksum.compute_for_string (ChecksumType.SHA256, url));
        }

        /** Shows the image of the address in the picture when it arrives (memory, disk, network); null only stores it. */
        public void load (string? url, Gtk.Picture? picture) {
            if (url == null || url == "" || !(url.has_prefix ("https://") || url.has_prefix ("http://"))) return;
            var t = memory.lookup (url);
            if (t != null) { if (picture != null) picture.paintable = t; return; }
            var list = waiting.lookup (url);
            if (list != null) { list.add (new SourceFuncWrapper (picture)); return; }
            list = new GenericArray<SourceFuncWrapper> ();
            list.add (new SourceFuncWrapper (picture));
            waiting.insert (url, list);
            fetch.begin (url);
        }

        async void fetch (string url) {
            Gdk.Texture? texture = null;
            var path = file_for (url);
            var file = File.new_for_path (path);
            try {
                if (file.query_exists ()) {
                    var bytes = yield file.load_bytes_async (null, null);
                    texture = Gdk.Texture.from_bytes (bytes);
                    // used now: the trim keeps recently used images longest
                    file.set_attribute_uint64 (FileAttribute.TIME_MODIFIED, get_real_time () / 1000000, FileQueryInfoFlags.NONE, null);
                }
            } catch (Error e) {
                texture = null;
            }
            if (texture == null && !data_saver) {
                try {
                    var msg = new Soup.Message ("GET", url);
                    if (msg != null) {
                        var bytes = yield http.send_and_read_async (msg, Priority.LOW, null);
                        if (msg.status_code == 200) {
                            texture = Gdk.Texture.from_bytes (bytes);
                            yield file.replace_contents_bytes_async (bytes, null, false, FileCreateFlags.PRIVATE, null, null);
                        }
                    }
                } catch (Error e) {
                    texture = null;
                }
            }
            var list = waiting.lookup (url);
            waiting.remove (url);
            if (texture == null) return;
            memory.insert (url, texture);
            order.push_tail (url);
            while (order.length > 120) memory.remove (order.pop_head ());
            if (list != null) foreach (var w in list.data) {
                var pic = w.get ();
                if (pic != null) pic.paintable = texture;
            }
        }

        /** Keeps the image cache within its limit, oldest first. */
        async void trim () {
            try {
                var d = File.new_for_path (dir);
                var en = yield d.enumerate_children_async ("standard::name,standard::size,time::modified", FileQueryInfoFlags.NONE, Priority.LOW, null);
                var infos = new GenericArray<FileInfo> ();
                int64 total = 0;
                while (true) {
                    var batch = yield en.next_files_async (100, Priority.LOW, null);
                    if (batch == null) break;
                    foreach (var i in batch) { infos.add (i); total += i.get_size (); }
                }
                if (total <= limit_bytes) return;
                infos.sort ((a, b) => (int) (a.get_modification_date_time ().to_unix () - b.get_modification_date_time ().to_unix ()).clamp (-1, 1));
                foreach (var i in infos.data) {
                    if (total <= limit_bytes) break;
                    FileUtils.remove (Path.build_filename (dir, i.get_name ()));
                    total -= i.get_size ();
                }
            } catch (Error e) {
            }
        }

        public int64 disk_bytes () {
            int64 total = 0;
            try {
                var en = File.new_for_path (dir).enumerate_children ("standard::size", FileQueryInfoFlags.NONE, null);
                FileInfo i;
                while ((i = en.next_file (null)) != null) total += i.get_size ();
            } catch (Error e) {
            }
            return total;
        }

        public void clear () {
            memory.remove_all ();
            try {
                var en = File.new_for_path (dir).enumerate_children ("standard::name", FileQueryInfoFlags.NONE, null);
                FileInfo i;
                while ((i = en.next_file (null)) != null) FileUtils.remove (Path.build_filename (dir, i.get_name ()));
            } catch (Error e) {
            }
        }
    }

    namespace Format {
        /** A date of the API (ISO 8601) in the user's locale; "" when there is none. */
        public string date (string? iso) {
            if (iso == null || iso == "") return "";
            var dt = new DateTime.from_iso8601 (iso, new TimeZone.utc ());
            if (dt == null) return iso;
            return dt.to_local ().format ("%x");
        }

        public string date_time (string? iso) {
            if (iso == null || iso == "") return "";
            var dt = new DateTime.from_iso8601 (iso, new TimeZone.utc ());
            if (dt == null) return iso;
            return dt.to_local ().format ("%x %X");
        }

        /** "Updated 12 minutes ago" for the age of a cached answer. */
        public string age (int64 seconds) {
            if (seconds < 60) return _("Updated just now");
            var minutes = (int) (seconds / 60);
            if (minutes < 60) return ngettext ("Updated %d minute ago", "Updated %d minutes ago", minutes).printf (minutes);
            var hours = minutes / 60;
            if (hours < 48) return ngettext ("Updated %d hour ago", "Updated %d hours ago", hours).printf (hours);
            var days = hours / 24;
            return ngettext ("Updated %d day ago", "Updated %d days ago", days).printf (days);
        }

        public string size (int64 bytes) {
            return GLib.format_size ((uint64) bytes);
        }
    }

    namespace Ui {
        /** A label that wraps and can be read by a screen reader as it is. */
        public Gtk.Label label (string text, string[] classes = {}, bool wrap = true) {
            var l = new Gtk.Label (text);
            l.xalign = 0;
            l.wrap = wrap;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            l.selectable = false;
            foreach (var c in classes) l.add_css_class (c);
            return l;
        }

        public Gtk.Widget clamp (Gtk.Widget child, int max = 720) {
            var c = new Adw.Clamp ();
            c.maximum_size = max;
            c.tightening_threshold = max - 120;
            c.child = child;
            return c;
        }

        public Gtk.Picture thumbnail (string? url, int size, string? alt) {
            var p = new Gtk.Picture ();
            p.content_fit = Gtk.ContentFit.COVER;
            p.set_size_request (size, size);
            p.can_shrink = true;
            p.add_css_class ("exp-thumb");
            p.overflow = Gtk.Overflow.HIDDEN;
            if (alt != null && alt != "") p.alternative_text = alt;
            else p.accessible_role = Gtk.AccessibleRole.PRESENTATION;
            if (url != null) Images.get_default ().load (url, p);
            return p;
        }

        /** The URL of an image alias of an Image field value, else its own URL. */
        public string? image_url (Json.Object? image, string alias) {
            if (image == null) return null;
            if (image.has_member ("variations") && image.get_member ("variations").get_node_type () == Json.NodeType.ARRAY) {
                foreach (var v in image.get_array_member ("variations").get_elements ()) {
                    if (v.get_node_type () != Json.NodeType.OBJECT) continue;
                    var vo = v.get_object ();
                    if (vo.get_string_member_with_default ("alias", "") == alias && vo.has_member ("url") && !vo.get_member ("url").is_null ())
                        return vo.get_string_member ("url");
                }
            }
            return image.has_member ("url") && !image.get_member ("url").is_null () ? image.get_string_member ("url") : null;
        }

        /** The first image field of a content's fields. */
        public Json.Object? first_image (Json.Object? content) {
            if (content == null || !content.has_member ("fields") || content.get_member ("fields").get_node_type () != Json.NodeType.OBJECT) return null;
            Json.Object? found = null;
            content.get_object_member ("fields").foreach_member ((o, k, v) => {
                if (found != null || v.get_node_type () != Json.NodeType.OBJECT) return;
                var vo = v.get_object ();
                if (vo.has_member ("variations") && vo.has_member ("url") && !vo.get_member ("url").is_null ()) found = vo;
            });
            return found;
        }

        public string str (Json.Object o, string name, string fallback = "") {
            if (!o.has_member (name)) return fallback;
            var n = o.get_member (name);
            if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
            if (n.get_value_type () == typeof (string)) return n.get_string ();
            if (n.get_value_type () == typeof (int64)) return n.get_int ().to_string ();
            if (n.get_value_type () == typeof (double)) return n.get_double ().to_string ();
            if (n.get_value_type () == typeof (bool)) return n.get_boolean () ? "1" : "0";
            return fallback;
        }

        public int64 num (Json.Object o, string name, int64 fallback = 0) {
            if (!o.has_member (name)) return fallback;
            var n = o.get_member (name);
            if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
            if (n.get_value_type () == typeof (int64)) return n.get_int ();
            if (n.get_value_type () == typeof (string)) return int64.parse (n.get_string ());
            if (n.get_value_type () == typeof (double)) return (int64) n.get_double ();
            return fallback;
        }
    }
}

namespace Exp {
    /**
     * A picture with a fixed natural size: a card or tile asks for this width whatever the size of the image, so a
     * flow box can put several of them in a row; the image is cropped to fill it. (Gtk.Picture is sealed: this is
     * a widget around one.)
     */
    public class CardPicture : Gtk.Widget {
        public Gtk.Picture picture { get; private set; }
        public int natural_width { get; set; default = 280; }
        public int natural_height { get; set; default = 150; }

        construct {
            picture = new Gtk.Picture ();
            picture.content_fit = Gtk.ContentFit.COVER;
            picture.can_shrink = true;
            picture.set_parent (this);
            overflow = Gtk.Overflow.HIDDEN;
        }

        public override void dispose () {
            if (picture != null) picture.unparent ();
            base.dispose ();
        }

        public override Gtk.SizeRequestMode get_request_mode () {
            return Gtk.SizeRequestMode.CONSTANT_SIZE;
        }

        public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                      out int minimum_baseline, out int natural_baseline) {
            minimum_baseline = natural_baseline = -1;
            if (orientation == Gtk.Orientation.HORIZONTAL) {
                minimum = 0;
                natural = natural_width;
            } else {
                minimum = natural = natural_height;
            }
        }

        public override void size_allocate (int width, int height, int baseline) {
            picture.allocate (width, height, baseline, null);
        }
    }
}
