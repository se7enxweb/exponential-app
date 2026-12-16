// SPDX-License-Identifier: GPL-2.0-or-later
// spec S2 (required test): the About screen shows links to doc.exponential.earth and to both online apps, with
// doc.exponential.earth first. Renders the two sections with the repository's default configuration.

Gtk.Widget? find_named (Gtk.Widget root, string name) {
    if (root.name == name)
        return root;
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = find_named (child, name);
        if (found != null)
            return found;
    }
    return null;
}

void main (string[] args) {
    // no Test.init: it makes the warnings of a headless session (no session bus) fatal
    if (!Gtk.init_check ()) {
        print ("no display: skipped\n");
        Process.exit (77);
    }
    Adw.init ();
    Exp.AppConfig cfg;
    try {
        string text;
        FileUtils.get_contents (Path.build_filename (Environment.get_variable ("SRCDIR") ?? "../..", "config", "app.config.json"), out text);
        cfg = Exp.AppConfig.parse (text);
    } catch (Error e) {
        cfg = Exp.AppConfig.defaults ();
    }

    check_links (cfg);
    print ("ok: documentation and try-it-online links render\n");
}

void check_links (Exp.AppConfig cfg) {
        string? opened = null;
        var docs = Exp.DocLinks.documentation_group (cfg, (url) => { opened = url; });
        var tryg = Exp.DocLinks.try_online_group (cfg, (url) => { opened = url; });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.append (docs);
        box.append (tryg);
        var win = new Gtk.Window ();
        win.child = box;
        win.present ();
        // let the window map and lay out (a short main loop, not a busy wait)
        var loop = new MainLoop ();
        Timeout.add (400, () => { loop.quit (); return Source.REMOVE; });
        loop.run ();

        var expect = new HashTable<string, string> (str_hash, str_equal);
        expect["about-docs"] = "https://doc.exponential.earth";
        expect["about-try-flutter"] = "https://se7enxweb.github.io/exponential-app/";
        expect["about-try-web"] = "https://se7enxweb.github.io/exponential-app/web/";
        expect["about-headless"] = "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md";
        expect["about-oauth"] = "https://doc.exponential.earth/exphelp/viewer/headless/authentication.md";
        expect["about-ezpedia"] = "https://ezpedia.exponential.earth";
        expect.foreach ((name, url) => {
            var row = find_named (box, name) as Adw.ActionRow;
            assert_nonnull (row);
            assert_cmpstr (row.subtitle, CompareOperator.EQ, url);
            assert_true (row.get_mapped ());
        });
        // doc.exponential.earth is the first row of the first section
        var first = find_named (docs, "about-docs") as Adw.ActionRow;
        assert_cmpstr (docs.title, CompareOperator.EQ, "Documentation");
        Graphene.Point p_docs, p_try;
        assert_true (first.compute_point (box, Graphene.Point () { x = 0, y = 0 }, out p_docs));
        assert_true (find_named (box, "about-try-flutter").compute_point (box, Graphene.Point () { x = 0, y = 0 }, out p_try));
        assert_true (p_docs.y < p_try.y);
        first.activate ();
        assert_cmpstr (opened, CompareOperator.EQ, "https://doc.exponential.earth");
        win.destroy ();
}
