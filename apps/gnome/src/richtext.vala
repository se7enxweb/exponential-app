// SPDX-License-Identifier: GPL-2.0-or-later
// Rich text (docs/spec.md, section 10): the html form of RichText parsed into blocks of styled spans, rendered by
// native widgets (ui/richtextview.vala), never by a web view. Unknown tags give their text.

namespace Exp.RichText {

    public enum BlockKind { PARAGRAPH, HEADING, LIST_ITEM, QUOTE, PRE, RULE, IMAGE, TABLE, CAPTION }

    public class Span : Object {
        public string text;
        public bool bold;
        public bool italic;
        public bool underline;
        public bool strike;
        public bool code;
        public string? href;
    }

    public class Block : Object {
        public BlockKind kind = BlockKind.PARAGRAPH;
        public int level = 0;          // heading 1-6; list depth 1..n
        public bool ordered = false;   // list item of <ol>
        public int number = 0;         // its number in an <ol>
        public int quote_depth = 0;
        public string? src = null;     // image
        public string? alt = null;     // image
        public GenericArray<Span> spans = new GenericArray<Span> ();
        public GenericArray<GenericArray<string>> rows = new GenericArray<GenericArray<string>> (); // table
        public bool header_row = false;

        public string plain_text () {
            var sb = new StringBuilder ();
            foreach (var s in spans.data) sb.append (s.text);
            return sb.str;
        }

        /** Pango markup of the spans; links as <a href>. */
        public string markup () {
            var sb = new StringBuilder ();
            foreach (var s in spans.data) {
                var t = Markup.escape_text (s.text);
                if (s.code) t = "<tt>" + t + "</tt>";
                if (s.bold) t = "<b>" + t + "</b>";
                if (s.italic) t = "<i>" + t + "</i>";
                if (s.underline) t = "<u>" + t + "</u>";
                if (s.strike) t = "<s>" + t + "</s>";
                if (s.href != null) t = "<a href=\"" + Markup.escape_text (s.href) + "\">" + t + "</a>";
                sb.append (t);
            }
            return sb.str;
        }
    }

    class Style {
        public bool bold; public bool italic; public bool underline; public bool strike; public bool code;
        public string? href;
        public Style copy () {
            var s = new Style ();
            s.bold = bold; s.italic = italic; s.underline = underline; s.strike = strike; s.code = code; s.href = href;
            return s;
        }
    }

    public string decode_entities (string text) {
        if (!text.contains ("&")) return text;
        var sb = new StringBuilder ();
        int i = 0;
        while (i < text.length) {
            if (text[i] == '&') {
                var end = text.index_of_char (';', i);
                if (end > i && end - i <= 10) {
                    var name = text.substring (i + 1, end - i - 1);
                    unichar ch = 0;
                    switch (name) {
                    case "amp": ch = '&'; break;
                    case "lt": ch = '<'; break;
                    case "gt": ch = '>'; break;
                    case "quot": ch = '"'; break;
                    case "apos": ch = '\''; break;
                    case "nbsp": ch = 0xa0; break;
                    case "shy": ch = 0xad; break;
                    case "ndash": ch = 0x2013; break;
                    case "mdash": ch = 0x2014; break;
                    case "hellip": ch = 0x2026; break;
                    case "laquo": ch = 0xab; break;
                    case "raquo": ch = 0xbb; break;
                    case "copy": ch = 0xa9; break;
                    case "euro": ch = 0x20ac; break;
                    default:
                        if (name.has_prefix ("#x") || name.has_prefix ("#X")) ch = (unichar) uint64.parse (name.substring (2), 16);
                        else if (name.has_prefix ("#")) ch = (unichar) uint64.parse (name.substring (1));
                        break;
                    }
                    if (ch != 0 && ch.validate ()) {
                        sb.append_unichar (ch);
                        i = end + 1;
                        continue;
                    }
                }
            }
            sb.append_c (text[i]);
            i++;
        }
        return sb.str;
    }

    string? attr (string tag, string name) {
        MatchInfo mi;
        try {
            var re = new Regex ("\\b" + name + "\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", RegexCompileFlags.CASELESS);
            if (re.match (tag, 0, out mi)) {
                var v = mi.fetch (2);
                if (v == null || v == "") v = mi.fetch (3);
                if (v == null || v == "") v = mi.fetch (4);
                return decode_entities (v ?? "");
            }
        } catch (RegexError e) {
        }
        return null;
    }

    /** Parses the html form of a rich text field. */
    public GenericArray<Block> parse (string? html) {
        var p = new Parser ();
        if (html != null) p.run (html);
        return p.blocks;
    }

    class Parser {
        public GenericArray<Block> blocks = new GenericArray<Block> ();
        Block? current = null;
        GenericArray<Style> styles = new GenericArray<Style> ();
        string[] lists = {};       // "ul" / "ol"
        int[] counters = {};
        int quote = 0;
        bool pre = false;
        bool in_table = false;
        Block? table = null;
        GenericArray<string>? row = null;
        StringBuilder? cell = null;
        int skip = 0;              // inside <script>/<style>/<head>

        Style style () {
            return styles.length > 0 ? styles[styles.length - 1] : new Style ();
        }

        void push_style (Style s) { styles.add (s); }
        void pop_style () { if (styles.length > 0) styles.remove_index (styles.length - 1); }

        void close_block () {
            if (current != null) {
                // trim the whitespace at the ends of the block (not in pre)
                if (current.kind != BlockKind.PRE && current.spans.length > 0) {
                    var first = current.spans[0];
                    first.text = first.text.chug ();
                    var last = current.spans[current.spans.length - 1];
                    last.text = last.text.chomp ();
                }
                var empty = true;
                foreach (var s in current.spans.data) if (s.text != "") { empty = false; break; }
                if (!empty || current.kind == BlockKind.RULE || current.kind == BlockKind.IMAGE) blocks.add (current);
            }
            current = null;
        }

        Block open_block (BlockKind kind) {
            close_block ();
            current = new Block ();
            current.kind = kind;
            current.quote_depth = quote;
            return current;
        }

        void text (string raw) {
            if (skip > 0) return;
            var t = decode_entities (raw);
            if (in_table) {
                if (cell != null) cell.append (collapse (t));
                return;
            }
            if (!pre) {
                t = collapse (t);
                if (current == null && t.strip () == "") return;
            }
            if (current == null) open_block (quote > 0 ? BlockKind.QUOTE : BlockKind.PARAGRAPH);
            // no double space across spans
            if (!pre && t.has_prefix (" ") && current.spans.length > 0 && current.spans[current.spans.length - 1].text.has_suffix (" "))
                t = t.substring (1);
            if (t == "") return;
            var st = style ();
            var span = new Span ();
            span.text = t;
            span.bold = st.bold; span.italic = st.italic; span.underline = st.underline; span.strike = st.strike;
            span.code = st.code || pre; span.href = st.href;
            current.spans.add (span);
        }

        static string collapse (string t) {
            var sb = new StringBuilder ();
            bool space = false;
            unichar c;
            int i = 0;
            while (t.get_next_char (ref i, out c)) {
                if (c == ' ' || c == '\n' || c == '\t' || c == '\r') {
                    if (!space) sb.append_c (' ');
                    space = true;
                } else {
                    sb.append_unichar (c);
                    space = false;
                }
            }
            return sb.str;
        }

        void line_break () {
            if (current == null) return;
            var span = new Span ();
            span.text = "\n";
            current.spans.add (span);
        }

        public void run (string html) {
            int i = 0;
            int n = html.length;
            while (i < n) {
                var lt = html.index_of_char ('<', i);
                if (lt < 0) { text (html.substring (i)); break; }
                if (lt > i) text (html.substring (i, lt - i));
                if (html.substring (lt).has_prefix ("<!--")) {
                    var end = html.index_of ("-->", lt + 4);
                    i = end < 0 ? n : end + 3;
                    continue;
                }
                var gt = html.index_of_char ('>', lt);
                if (gt < 0) { text (html.substring (lt)); break; }
                tag (html.substring (lt + 1, gt - lt - 1));
                i = gt + 1;
            }
            if (in_table) end_table ();
            close_block ();
        }

        void tag (string raw) {
            var t = raw.strip ();
            if (t == "" || t.has_prefix ("!") || t.has_prefix ("?")) return;
            var closing = t.has_prefix ("/");
            if (closing) t = t.substring (1).strip ();
            var self_closing = t.has_suffix ("/");
            int sp = 0;
            while (sp < t.length && (t[sp].isalnum ())) sp++;
            var name = t.substring (0, sp).down ();

            if (name == "script" || name == "style" || name == "head") {
                if (!self_closing) skip += closing ? -1 : 1;
                if (skip < 0) skip = 0;
                return;
            }
            if (skip > 0) return;

            if (in_table && !(name == "table" || name == "tr" || name == "td" || name == "th" || name == "br" || name == "thead" || name == "tbody")) return;

            switch (name) {
            case "p": case "div": case "section": case "article":
                if (closing) close_block (); else open_block (quote > 0 ? BlockKind.QUOTE : BlockKind.PARAGRAPH);
                break;
            case "h1": case "h2": case "h3": case "h4": case "h5": case "h6":
                if (closing) close_block ();
                else { var b = open_block (BlockKind.HEADING); b.level = name[1] - '0'; }
                break;
            case "ul": case "ol":
                if (closing) {
                    close_block ();
                    if (lists.length > 0) { lists.resize (lists.length - 1); counters.resize (counters.length - 1); }
                } else {
                    close_block ();
                    lists += name;
                    counters += 0;
                }
                break;
            case "li":
                if (closing) close_block ();
                else {
                    var b = open_block (BlockKind.LIST_ITEM);
                    b.level = int.max (1, lists.length);
                    if (lists.length > 0 && lists[lists.length - 1] == "ol") {
                        counters[counters.length - 1]++;
                        b.ordered = true;
                        b.number = counters[counters.length - 1];
                    }
                }
                break;
            case "blockquote":
                close_block ();
                quote += closing ? -1 : 1;
                if (quote < 0) quote = 0;
                break;
            case "pre":
                if (closing) { close_block (); pre = false; }
                else { open_block (BlockKind.PRE); pre = true; }
                break;
            case "hr":
                open_block (BlockKind.RULE);
                close_block ();
                break;
            case "br":
                if (in_table) { if (cell != null) cell.append (" "); }
                else line_break ();
                break;
            case "img":
                if (!closing) {
                    var b = open_block (BlockKind.IMAGE);
                    b.src = attr (t, "src");
                    b.alt = attr (t, "alt");
                    close_block ();
                }
                break;
            case "figcaption":
                if (closing) close_block (); else open_block (BlockKind.CAPTION);
                break;
            case "figure":
                close_block ();
                break;
            case "table":
                if (closing) end_table ();
                else {
                    close_block ();
                    in_table = true;
                    table = new Block ();
                    table.kind = BlockKind.TABLE;
                    table.quote_depth = quote;
                }
                break;
            case "tr":
                if (!in_table) break;
                if (closing) end_row ();
                else { end_row (); row = new GenericArray<string> (); }
                break;
            case "td": case "th":
                if (!in_table) break;
                if (closing) end_cell ();
                else {
                    end_cell ();
                    if (row == null) row = new GenericArray<string> ();
                    if (name == "th" && table.rows.length == 0) table.header_row = true;
                    cell = new StringBuilder ();
                }
                break;
            case "strong": case "b":
                styled (closing, (s) => { s.bold = true; });
                break;
            case "em": case "i":
                styled (closing, (s) => { s.italic = true; });
                break;
            case "u":
                styled (closing, (s) => { s.underline = true; });
                break;
            case "s": case "strike": case "del":
                styled (closing, (s) => { s.strike = true; });
                break;
            case "code": case "kbd": case "samp": case "tt":
                styled (closing, (s) => { s.code = true; });
                break;
            case "a": {
                var href = closing ? null : attr (t, "href");
                styled (closing, (s) => { s.href = href; });
                break;
            }
            default:
                // unknown tags give their text
                break;
            }
        }

        delegate void Change (Style s);

        void styled (bool closing, Change change) {
            if (closing) { pop_style (); return; }
            var s = style ().copy ();
            change (s);
            push_style (s);
        }

        void end_cell () {
            if (cell != null && row != null) row.add (cell.str.strip ());
            cell = null;
        }

        void end_row () {
            end_cell ();
            if (row != null && row.length > 0 && table != null) table.rows.add (row);
            row = null;
        }

        void end_table () {
            end_row ();
            if (table != null && table.rows.length > 0) blocks.add (table);
            table = null;
            in_table = false;
        }
    }
}
