// SPDX-License-Identifier: GPL-2.0-or-later
// The offline cache policy of spec 8.
int64 now = 1000;

Exp.Cache open () {
    try {
        var c = new Exp.Cache (":memory:");
        c.set_clock (() => now);
        return c;
    } catch (Error e) {
        error (e.message);
    }
}

void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/cache/key", () => {
        assert_cmpstr (Exp.Cache.key ("demo", "get", "/locations/2?lang=x", null), CompareOperator.EQ, "demo GET /locations/2?lang=x anon");
        assert_cmpstr (Exp.Cache.key ("demo", "GET", "/locations/2", "14"), CompareOperator.EQ, "demo GET /locations/2 14");
    });
    Test.add_func ("/cache/etag-and-revalidate", () => {
        var c = open ();
        try {
            var k = Exp.Cache.key ("demo", "GET", "/version", null);
            c.put (k, "demo", null, "{\"api\":1}", "\"abc\"");
            var e = c.get (k);
            assert_cmpstr (e.etag, CompareOperator.EQ, "\"abc\"");
            assert_cmpstr (e.body, CompareOperator.EQ, "{\"api\":1}");
            now = 1400;
            assert_true (e.age (now) == 400);
            c.revalidated (k);
            assert_true (c.get (k).fetched_at == 1400);
            assert_null (c.get ("missing"));
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/cache/lru-keeps-pinned", () => {
        var c = open ();
        try {
            var body = string.nfill (1000, 'x');
            now = 1;
            c.put ("a", "demo", null, body, null);
            c.pin ("a", true);
            now = 2;
            c.put ("b", "demo", null, body, null);
            now = 3;
            c.put ("c", "demo", null, body, null);
            now = 4;
            c.get ("b"); // b is used again: c is now the least recently used of the unpinned
            c.limit_bytes = 2100;
            now = 5;
            c.evict ();
            assert_nonnull (c.get ("a"));
            assert_nonnull (c.get ("b"));
            assert_null (c.get ("c"));
            c.limit_bytes = 10;
            c.evict ();
            assert_nonnull (c.get ("a"));   // pinned entries are never evicted
            assert_null (c.get ("b"));
            assert_cmpint ((int) c.pinned_bytes ("demo"), CompareOperator.GE, 1000);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/cache/pin-survives-refresh", () => {
        var c = open ();
        try {
            c.put ("p", "demo", null, "{}", "\"1\"", "Name", null);
            c.pin ("p", true);
            c.put ("p", "demo", null, "{\"x\":1}", "\"2\"");
            var e = c.get ("p");
            assert_true (e.pinned);
            assert_cmpstr (e.name, CompareOperator.EQ, "Name");
            assert_cmpint (c.pinned ("demo").length, CompareOperator.EQ, 1);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/cache/sign-out-forgets-private", () => {
        var c = open ();
        try {
            c.put ("anon", "demo", null, "{}", null);
            c.put ("mine", "demo", "14", "{}", null);
            c.put ("other-site", "news", "14", "{}", null);
            c.forget_private ("demo");
            assert_nonnull (c.get ("anon"));
            assert_null (c.get ("mine"));
            assert_nonnull (c.get ("other-site"));
            c.forget_site ("news");
            assert_null (c.get ("other-site"));
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/cache/local-search", () => {
        var c = open ();
        try {
            c.put ("1", "demo", null, "{\"id\":1}", null, "Running shoes", "Light and fast");
            c.put ("2", "demo", null, "{\"id\":2}", null, "Hiking boots", "For 100% of trails");
            c.put ("3", "demo", "14", "{\"id\":3}", null, "Private running plan", "");
            c.put ("4", "news", null, "{\"id\":4}", null, "Running news", "");
            assert_cmpint (c.search ("demo", null, "running").length, CompareOperator.EQ, 1);
            assert_cmpint (c.search ("demo", "14", "running").length, CompareOperator.EQ, 2);
            assert_cmpint (c.search ("demo", null, "fast").length, CompareOperator.EQ, 1);
            assert_cmpint (c.search ("demo", null, "100%").length, CompareOperator.EQ, 1);
            assert_cmpint (c.search ("demo", null, "_").length, CompareOperator.EQ, 0);
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.add_func ("/cache/clear-unpinned", () => {
        var c = open ();
        try {
            c.put ("a", "demo", null, "{}", null);
            c.put ("b", "demo", null, "{}", null);
            c.pin ("b", true);
            c.clear_unpinned ();
            assert_null (c.get ("a"));
            assert_nonnull (c.get ("b"));
        } catch (Error e) {
            error (e.message);
        }
    });
    Test.run ();
}
