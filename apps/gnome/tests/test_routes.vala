// SPDX-License-Identifier: GPL-2.0-or-later
void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/routes/paths", () => {
        assert_true (Exp.Route.parse ("/").kind == Exp.RouteKind.HOME);
        assert_true (Exp.Route.parse ("").kind == Exp.RouteKind.HOME);
        var r = Exp.Route.parse ("/browse/61");
        assert_true (r.kind == Exp.RouteKind.BROWSE && r.id == 61);
        r = Exp.Route.parse ("/content/57");
        assert_true (r.kind == Exp.RouteKind.CONTENT && r.id == 57);
        r = Exp.Route.parse ("/location/2");
        assert_true (r.kind == Exp.RouteKind.LOCATION && r.id == 2);
        r = Exp.Route.parse ("/s/demo");
        assert_true (r.kind == Exp.RouteKind.SITE && r.text == "demo");
        r = Exp.Route.parse ("/path/about/company%20history");
        assert_true (r.kind == Exp.RouteKind.PATH);
        assert_cmpstr (r.text, CompareOperator.EQ, "/about/company history");
        assert_true (Exp.Route.parse ("/saved").kind == Exp.RouteKind.SAVED);
        assert_true (Exp.Route.parse ("/settings").kind == Exp.RouteKind.SETTINGS);
        assert_true (Exp.Route.parse ("/about").kind == Exp.RouteKind.ABOUT);
    });
    Test.add_func ("/routes/search", () => {
        var r = Exp.Route.parse ("/search?q=running+shoes&classes=article");
        assert_true (r.kind == Exp.RouteKind.SEARCH);
        assert_cmpstr (r.text, CompareOperator.EQ, "running shoes");
        assert_cmpstr (r.param ("classes"), CompareOperator.EQ, "article");
    });
    Test.add_func ("/routes/editor-admin", () => {
        assert_true (Exp.Route.parse ("/edit/drafts").kind == Exp.RouteKind.DRAFTS);
        var r = Exp.Route.parse ("/edit/new?parent=61&class=article");
        assert_true (r.kind == Exp.RouteKind.EDIT_NEW && r.id == 61 && r.text == "article");
        r = Exp.Route.parse ("/edit/57/3?language=ger-DE");
        assert_true (r.kind == Exp.RouteKind.EDIT && r.id == 57 && r.version == 3 && r.text == "ger-DE");
        r = Exp.Route.parse ("/edit/57/versions");
        assert_true (r.kind == Exp.RouteKind.VERSIONS && r.id == 57);
        assert_true (Exp.Route.parse ("/admin").kind == Exp.RouteKind.ADMIN);
        assert_true (Exp.Route.parse ("/admin/cache").kind == Exp.RouteKind.ADMIN_CACHE);
        assert_true (Exp.Route.parse ("/admin/system").kind == Exp.RouteKind.ADMIN_SYSTEM);
        assert_true (Exp.Route.parse ("/admin/notifications").kind == Exp.RouteKind.ADMIN_NOTIFICATIONS);
    });
    Test.add_func ("/routes/scheme", () => {
        var r = Exp.Route.parse ("earth.exponential.app:/oauth/callback?code=abc&state=x%2By", "earth.exponential.app");
        assert_true (r.kind == Exp.RouteKind.OAUTH_CALLBACK);
        assert_cmpstr (r.param ("code"), CompareOperator.EQ, "abc");
        assert_cmpstr (r.param ("state"), CompareOperator.EQ, "x+y");
        r = Exp.Route.parse ("earth.exponential.app://browse/2", "earth.exponential.app");
        assert_true (r.kind == Exp.RouteKind.BROWSE && r.id == 2);
    });
    Test.add_func ("/routes/invalid", () => {
        assert_true (Exp.Route.parse ("/browse/abc").kind == Exp.RouteKind.UNKNOWN);
        assert_true (Exp.Route.parse ("/browse/0").kind == Exp.RouteKind.UNKNOWN);
        assert_true (Exp.Route.parse ("/content/1/2").kind == Exp.RouteKind.UNKNOWN);
        assert_true (Exp.Route.parse ("/nowhere").kind == Exp.RouteKind.UNKNOWN);
        assert_true (Exp.Route.parse ("/browse/99999999999999999999").kind == Exp.RouteKind.UNKNOWN);
    });
    Test.run ();
}
