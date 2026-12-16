// SPDX-License-Identifier: GPL-2.0-or-later
void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/config/repository-default", () => {
        string text;
        try {
            FileUtils.get_contents (Path.build_filename (Environment.get_variable ("SRCDIR") ?? "../..", "config", "app.config.json"), out text);
        } catch (Error e) {
            Test.skip ("config/app.config.json not found");
            return;
        }
        try {
            var c = Exp.AppConfig.parse (text);
            assert_cmpstr (c.name, CompareOperator.EQ, "Exponential");
            assert_cmpstr (c.url_scheme, CompareOperator.EQ, "earth.exponential.app");
            assert_cmpstr (c.redirect_uri (), CompareOperator.EQ, "earth.exponential.app:/oauth/callback");
            assert_cmpint (c.sites.length, CompareOperator.EQ, 1);
            assert_cmpstr (c.sites[0].client_id, CompareOperator.EQ, "exponential-app");
            assert_cmpint (c.warnings.length, CompareOperator.EQ, 0);
            assert_cmpstr (c.copyright_holder, CompareOperator.EQ, "Exponential Foundation and 7x");
            assert_cmpint (c.copyright_start_year, CompareOperator.EQ, 1998);
            assert_cmpstr (c.forum_url, CompareOperator.EQ, "https://share.exponential.earth");
            assert_cmpstr (c.docs_url, CompareOperator.EQ, "https://doc.exponential.earth");
            assert_cmpstr (c.flutter_web_url, CompareOperator.EQ, "https://se7enxweb.github.io/exponential-app/");
            assert_cmpstr (c.web_app_url, CompareOperator.EQ, "https://se7enxweb.github.io/exponential-app/web/");
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/config/defaults", () => {
        try {
            var c = Exp.AppConfig.parse ("{}");
            assert_cmpstr (c.name, CompareOperator.EQ, "Exponential");
            assert_cmpstr (c.primary, CompareOperator.EQ, "#F15A28");
            assert_true (c.mode_reader && c.mode_editor && c.mode_admin);
            assert_true (c.allow_user_sites);
            assert_true (c.require_alt_text);
            assert_cmpstr (c.image_alias, CompareOperator.EQ, "large");
            assert_cmpstr (c.default_site, CompareOperator.EQ, "demo");
            assert_cmpint (c.sites.length, CompareOperator.EQ, 1);
            assert_cmpint (c.locales.length, CompareOperator.EQ, 2);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/config/white-label", () => {
        try {
            var c = Exp.AppConfig.parse ("""{"app":{"name":"Acme News","urlScheme":"com.acme.news"},
                "brand":{"primary":"#FF0000"},"modes":{"editor":false,"admin":false},
                "sites":{"default":"acme","allowUserSites":false,"list":[
                  {"id":"acme","name":"Acme","baseUrl":"https://acme.example","oauth":{"clientId":"acme-app","redirectUri":"http://127.0.0.1:47913/oauth/callback"}},
                  {"id":"broken","name":"No URL"}]},
                "media":{"defaultParentLocationId":51}}""");
            assert_cmpstr (c.name, CompareOperator.EQ, "Acme News");
            assert_cmpstr (c.short_name, CompareOperator.EQ, "Acme News");
            assert_cmpstr (c.redirect_uri (), CompareOperator.EQ, "com.acme.news:/oauth/callback");
            assert_false (c.mode_editor);
            assert_false (c.mode_admin);
            assert_true (c.mode_reader);
            assert_false (c.allow_user_sites);
            assert_cmpint (c.sites.length, CompareOperator.EQ, 1);
            assert_cmpstr (c.sites[0].client_id, CompareOperator.EQ, "acme-app");
            assert_cmpstr (c.sites[0].redirect_uri, CompareOperator.EQ, "http://127.0.0.1:47913/oauth/callback");
            assert_cmpint ((int) c.default_parent_location_id, CompareOperator.EQ, 51);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/config/unknown-keys-warned", () => {
        try {
            var c = Exp.AppConfig.parse ("""{"colour":"red","app":{"nickname":"x","copyrightHolder":"Acme"},"features":{"offline":false,"sparkles":true},
                "support":{"forumUrl":"https://forum.acme.example","fax":"0"}}""");
            assert_cmpint (c.warnings.length, CompareOperator.EQ, 4);
            assert_cmpstr (c.copyright_holder, CompareOperator.EQ, "Acme");
            assert_cmpstr (c.forum_url, CompareOperator.EQ, "https://forum.acme.example");
            assert_false (c.offline);
            var all = string.joinv (",", c.warnings.data);
            assert_true ("colour" in all && "app.nickname" in all && "features.sparkles" in all && "support.fax" in all);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/config/wrong-types-take-defaults", () => {
        try {
            var c = Exp.AppConfig.parse ("""{"app":{"name":42},"modes":{"admin":"no"}}""");
            assert_cmpstr (c.name, CompareOperator.EQ, "Exponential");
            assert_true (c.mode_admin);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/config/not-an-object", () => {
        try {
            Exp.AppConfig.parse ("[1,2]");
            assert_not_reached ();
        } catch (Error e) {
        }
    });
    Test.run ();
}
