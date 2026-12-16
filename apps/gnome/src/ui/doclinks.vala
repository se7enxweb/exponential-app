// SPDX-License-Identifier: GPL-2.0-or-later
// The Documentation and Try it online sections of S2 About (spec section 4): doc.exponential.earth first and most
// prominent, directly under the version block. Built without the window, so the UI test can render them on its own.

namespace Exp.DocLinks {

    public delegate void OpenUri (string url);

    /** "Documentation": doc.exponential.earth as the primary row, then the guides, eZpedia and exponential.earth. */
    public Adw.PreferencesGroup documentation_group (AppConfig cfg, owned OpenUri open) {
        var g = new Adw.PreferencesGroup ();
        g.title = _("Documentation");
        g.name = "about-documentation";
        var shared_open = (owned) open;

        var docs = new Adw.ActionRow ();
        docs.name = "about-docs";
        docs.title = _("doc.exponential.earth — Documentation");
        docs.subtitle = Markup.escape_text (cfg.docs_url);
        docs.activatable = true;
        docs.add_css_class ("property");
        docs.add_css_class ("accent");
        var icon = new Gtk.Image.from_icon_name ("help-browser-symbolic");
        icon.pixel_size = 32;
        icon.add_css_class ("accent");
        icon.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        docs.add_prefix (icon);
        var go = new Gtk.Image.from_icon_name ("adw-external-link-symbolic");
        go.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        docs.add_suffix (go);
        docs.update_property (Gtk.AccessibleProperty.DESCRIPTION, _("Link, opens %s in the browser").printf (cfg.docs_url), -1);
        var docs_url = cfg.docs_url;
        docs.activated.connect (() => shared_open (docs_url));
        g.add (docs);

        g.add (link ("about-headless", _("Headless contract guide"), cfg.headless_guide_url, shared_open));
        g.add (link ("about-oauth", _("OAuth for apps guide"), cfg.oauth_guide_url, shared_open));
        g.add (link ("about-ezpedia", "eZpedia", cfg.wiki_url, shared_open));
        g.add (link ("about-website", "exponential.earth", cfg.website_url, shared_open));
        return g;
    }

    /** "Try it online": the hosted Flutter web app and the web app. */
    public Adw.PreferencesGroup try_online_group (AppConfig cfg, owned OpenUri open) {
        var g = new Adw.PreferencesGroup ();
        g.title = _("Try it online");
        g.name = "about-try";
        var shared_open = (owned) open;
        g.add (link ("about-try-flutter", _("Flutter web app"), cfg.flutter_web_url, shared_open));
        g.add (link ("about-try-web", _("Web app"), cfg.web_app_url, shared_open));
        g.add (link ("about-try-web-about", _("About the web app"), cfg.web_app_about_url, shared_open));
        return g;
    }

    Adw.ActionRow link (string name, string title, string url, OpenUri open) {
        var r = new Adw.ActionRow ();
        r.name = name;
        r.title = title;
        r.subtitle = Markup.escape_text (url);
        r.activatable = true;
        var icon = new Gtk.Image.from_icon_name ("adw-external-link-symbolic");
        icon.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        r.add_suffix (icon);
        r.update_property (Gtk.AccessibleProperty.DESCRIPTION, _("Link, opens %s in the browser").printf (url), -1);
        r.activated.connect (() => open (url));
        return r;
    }
}
