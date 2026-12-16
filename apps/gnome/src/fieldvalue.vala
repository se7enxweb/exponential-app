// SPDX-License-Identifier: GPL-2.0-or-later
// Field values as the datatypes read them from a string (docs/spec.md, section 9; the exact formats are the
// kernel's, doc/eng-us/headless/datatypes.md, "Writing fields").

namespace Exp.FieldValue {

    /** The datatypes of the Core set of the spec, which have a field editor of their own. */
    public const string[] CORE = {
        "ezstring", "eztext", "ezxmltext", "ezinteger", "ezfloat", "ezboolean", "ezdate", "ezdatetime", "eztime",
        "ezemail", "ezurl", "ezimage", "ezbinaryfile", "ezselection", "ezobjectrelation", "ezobjectrelationlist",
        "ezkeyword"
    };

    /** Datatypes that never appear in the form. */
    public const string[] HIDDEN = { "ezuser", "ezpassword" };

    public bool is_core (string datatype) {
        return datatype in CORE;
    }

    public bool is_file (string datatype) {
        return datatype == "ezimage" || datatype == "ezbinaryfile" || datatype == "ezmedia";
    }

    /** ezinteger: digits with an optional minus; "" for no value. Null when the text is not an integer. */
    public string? integer (string text) {
        var t = text.strip ();
        if (t == "") return "";
        if (!/^[-+]?[0-9]{1,18}$/.match (t)) return null;
        return int64.parse (t).to_string ();
    }

    /**
     * ezfloat: the number written with a dot. Accepts the decimal comma of the user's locale and spaces or
     * thousands separators of the other kind ("1.234,5" and "1,234.5" both become 1234.5).
     */
    public string? decimal (string text) {
        var t = text.strip ().replace (" ", "").replace (" ", "").replace (" ", "");
        if (t == "") return "";
        var comma = t.last_index_of_char (',');
        var dot = t.last_index_of_char ('.');
        if (comma >= 0 && dot >= 0) {
            if (comma > dot) t = t.replace (".", "").replace (",", ".");
            else t = t.replace (",", "");
        } else if (comma >= 0) {
            t = t.replace (",", ".");
        }
        if (!/^[-+]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][-+]?[0-9]+)?$/.match (t)) return null;
        var v = double.parse (t);
        if (!v.is_finite ()) return null;
        var s = "%.15g".printf (v);
        return s.contains ("e") ? v.to_string () : s;
    }

    public string boolean (bool on) {
        return on ? "1" : "0";
    }

    /** ezdate: Unix timestamp of the day at 00:00 in the given zone (the user's by default). */
    public string date (int year, int month, int day, TimeZone? zone = null) {
        var dt = new DateTime (zone ?? new TimeZone.local (), year, month, day, 0, 0, 0);
        return dt.to_unix ().to_string ();
    }

    /** ezdatetime: Unix timestamp. */
    public string datetime (DateTime dt) {
        return dt.to_unix ().to_string ();
    }

    /** eztime: HH:MM (the kernel also reads HH:MM:SS). */
    public string time (int hour, int minute) {
        return "%02d:%02d".printf (hour.clamp (0, 23), minute.clamp (0, 59));
    }

    /** A plausible e-mail address: one @, something on both sides, a dot in the domain, no spaces or controls. */
    public bool email_valid (string text) {
        return text == "" || /^[^\s@<>()\[\],;:"]+@[^\s@<>()\[\],;:"]+\.[^\s@<>()\[\],;:".]{2,}$/.match (text);
    }

    /** ezurl: url or url|label. Only http(s), mailto and tel links (a script URL is refused by the kernel too). */
    public string? url (string address, string label) {
        var a = address.strip ();
        if (a == "") return "";
        var low = a.down ();
        if (!(low.has_prefix ("http://") || low.has_prefix ("https://") || low.has_prefix ("mailto:") || low.has_prefix ("tel:")))
            return null;
        var l = label.strip ().replace ("|", "/");
        return l == "" ? a : a + "|" + l;
    }

    /** ezselection: the names of the chosen options, |-separated. */
    public string selection (string[] names) {
        string[] clean = {};
        foreach (var n in names) clean += n.replace ("|", "");
        return string.joinv ("|", clean);
    }

    /** ezobjectrelation: the object id, "" for none. */
    public string relation (int64 object_id) {
        return object_id > 0 ? object_id.to_string () : "";
    }

    /** ezobjectrelationlist: object ids, -separated, in the order given. */
    public string relation_list (int64[] ids) {
        string[] parts = {};
        foreach (var id in ids) if (id > 0) parts += id.to_string ();
        return string.joinv ("-", parts);
    }

    /** ezkeyword: comma separated, trimmed, empty ones and duplicates left out. */
    public string keywords (string[] words) {
        string[] parts = {};
        foreach (var w in words) {
            var t = w.strip ().replace (",", " ");
            if (t != "" && !(t in parts)) parts += t;
        }
        return string.joinv (", ", parts);
    }

    /** The keywords of a stored value ("a, b,c"). */
    public string[] split_keywords (string? value) {
        string[] out_ = {};
        if (value == null) return out_;
        foreach (var w in value.split (",")) {
            var t = w.strip ();
            if (t != "") out_ += t;
        }
        return out_;
    }

    /**
     * Checks a value before it is sent; null when it is fine, else the message for the field.
     * The server checks again; its BAD_USER_INPUT message is shown at the field as well.
     */
    public string? validate (string datatype, string value, bool required) {
        if (required && value.strip () == "" && !is_file (datatype) && datatype != "ezboolean")
            return _("This field is required.");
        switch (datatype) {
        case "ezinteger":
            return integer (value) == null ? _("Enter a whole number.") : null;
        case "ezfloat":
            return decimal (value) == null ? _("Enter a number.") : null;
        case "ezemail":
            return email_valid (value.strip ()) ? null : _("Enter a valid e-mail address.");
        default:
            return null;
        }
    }
}
