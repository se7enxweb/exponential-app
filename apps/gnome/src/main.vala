// SPDX-License-Identifier: GPL-2.0-or-later

int main (string[] args) {
    // The language of the app (S1) is read before gettext starts: a preference other than "system" wins.
    var state = Exp.Store.default_path (APP_ID);
    try {
        string text;
        if (FileUtils.get_contents (state, out text)) {
            var p = new Json.Parser ();
            p.load_from_data (text);
            var lang = p.get_root ().get_object ().get_string_member_with_default ("language", "system");
            if (lang == "en" || lang == "de") Environment.set_variable ("LANGUAGE", lang, true);
        }
    } catch (Error e) {
    }
    Intl.setlocale (LocaleCategory.ALL, "");
    Intl.bindtextdomain (GETTEXT_PACKAGE, LOCALEDIR);
    Intl.bind_textdomain_codeset (GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (GETTEXT_PACKAGE);
    Environment.set_application_name ("Exponential");
    return new Exp.Application ().run (args);
}
