// SPDX-License-Identifier: GPL-2.0-or-later
// The transport of a site against tests/mock_server.py: ETags and the cache, offline answers, the token refresh
// after a 401, GraphQL errors at the field, multipart uploads, the site check of spec 7.

Subprocess? server = null;
string base_url;

MainLoop loop;

void finish (AsyncResult r, Error? e) {
    if (e != null) error ("%s", e.message);
    loop.quit ();
}


Exp.SiteClient client (Exp.Cache? cache, string? url = null) {
    var s = new Exp.Site ();
    s.id = "mock";
    s.name = "Mock";
    s.base_url = url ?? base_url;
    s.client_id = "exponential-app";
    return new Exp.SiteClient (s, new Soup.Session (), cache, null);
}

Exp.Cache memory_cache () {
    try { return new Exp.Cache (":memory:"); } catch (Error e) { error (e.message); }
}

void main (string[] args) {
    Test.init (ref args);
    try {
        server = new Subprocess (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE, "python3", Environment.get_variable ("MOCK_SERVER") ?? "tests/mock_server.py", "0");
        var port = new DataInputStream (server.get_stdout_pipe ()).read_line (null);
        base_url = "http://127.0.0.1:" + port.strip ();
    } catch (Error e) {
        error ("mock server: %s", e.message);
    }

    Test.add_func ("/client/etag-cache", () => { loop = new MainLoop (); etag_cache.begin ((o, r) => { try { etag_cache.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/offline-answers-from-cache", () => { loop = new MainLoop (); offline.begin ((o, r) => { try { offline.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/refresh-after-401", () => { loop = new MainLoop (); refresh.begin ((o, r) => { try { refresh.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/refresh-fails-signs-out", () => { loop = new MainLoop (); refresh_fails.begin ((o, r) => { try { refresh_fails.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/graphql-error-at-field", () => { loop = new MainLoop (); graphql_errors.begin ((o, r) => { try { graphql_errors.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/graphql-mutation", () => { loop = new MainLoop (); graphql_mutation.begin ((o, r) => { try { graphql_mutation.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/multipart-upload", () => { loop = new MainLoop (); upload.begin ((o, r) => { try { upload.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/site-check", () => { loop = new MainLoop (); site_check.begin ((o, r) => { try { site_check.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/token-exchange", () => { loop = new MainLoop (); token_exchange.begin ((o, r) => { try { token_exchange.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/feature-set", () => { loop = new MainLoop (); feature_set.begin ((o, r) => { try { feature_set.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/models", () => { loop = new MainLoop (); models.begin ((o, r) => { try { models.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    var rc = Test.run ();
    server.force_exit ();
    try { server.wait (null); } catch (Error e) { }
    Process.exit (rc);
}

async void etag_cache () throws Error {
    var cache = memory_cache ();
    var c = client (cache);
    assert_null (c.cached ("/locations/2/children?limit=25"));
    var a = yield c.fetch ("/locations/2/children?limit=25");
    assert_false (a.from_cache);
    assert_cmpint ((int) a.node.get_object ().get_int_member ("total"), CompareOperator.EQ, 5);
    assert_cmpstr (c.served_schema_hash, CompareOperator.EQ, "da5fb4df49c5");
    var e = cache.get (Exp.Cache.key ("mock", "GET", "/locations/2/children?limit=25", null));
    assert_nonnull (e);
    assert_true (e.etag != null && e.etag.has_prefix ("\""));
    // the second request sends If-None-Match and gets 304; the stored body is the answer
    var b = yield c.fetch ("/locations/2/children?limit=25");
    assert_cmpint ((int) b.node.get_object ().get_int_member ("total"), CompareOperator.EQ, 5);
    var cached = c.cached ("/locations/2/children?limit=25");
    assert_nonnull (cached);
    assert_true (cached.from_cache);
    // the items of a page are searchable offline
    assert_cmpint (cache.search ("mock", null, "coast").length, CompareOperator.GE, 1);
}

async void offline () throws Error {
    var cache = memory_cache ();
    yield client (cache).fetch ("/version");
    var dead = client (cache, "http://127.0.0.1:9");
    var a = yield dead.fetch ("/version");
    assert_true (a.from_cache);
    assert_true (dead.offline);
    try {
        yield dead.fetch ("/classes");
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.NETWORK);
    }
}

async void refresh () throws Error {
    var c = client (null);
    var s = new Exp.Session ();
    s.site_id = "mock";
    s.access_token = "expired";
    s.refresh_token = "r1";
    s.expires_at = get_real_time () / 1000000 + 3000; // not expiring yet: the 401 triggers the refresh
    c.session = s;
    var a = yield c.fetch ("/version");
    assert_nonnull (a);
    assert_cmpstr (c.session.access_token, CompareOperator.EQ, "good");
    assert_cmpstr (c.session.refresh_token, CompareOperator.EQ, "r2");
    // a token 60 s before expiry is refreshed before the request
    c.session.access_token = "expired";
    c.session.refresh_token = "r1";
    c.session.expires_at = get_real_time () / 1000000 + 30;
    yield c.fetch ("/classes");
    assert_cmpstr (c.session.access_token, CompareOperator.EQ, "good");
}

async void refresh_fails () throws Error {
    var cache = memory_cache ();
    var c = client (cache);
    cache.put (Exp.Cache.key ("mock", "GET", "/x", "14"), "mock", "14", "{}", null);
    var s = new Exp.Session ();
    s.site_id = "mock";
    s.access_token = "expired";
    s.refresh_token = "wrong";
    s.expires_at = get_real_time () / 1000000 + 3000;
    c.session = s;
    bool lost = false;
    c.session_lost.connect (() => lost = true);
    try {
        yield c.fetch ("/version");
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.UNAUTHORIZED || Exp.Failures.kind_of (e) == Exp.FailureKind.BAD_INPUT);
    }
    assert_true (lost);
    assert_null (c.session);
    assert_null (cache.get (Exp.Cache.key ("mock", "GET", "/x", "14")));
}

Exp.Session good () {
    var s = new Exp.Session ();
    s.site_id = "mock";
    s.access_token = "good";
    s.refresh_token = "r1";
    s.expires_at = get_real_time () / 1000000 + 3600;
    return s;
}

async void graphql_errors () throws Error {
    var c = client (null);
    c.session = good ();
    var v = new Json.Object ();
    v.set_int_member ("id", 161);
    var fields = new Json.Array ();
    var f = new Json.Object ();
    f.set_string_member ("identifier", "title");
    f.set_string_member ("value", string.nfill (120, 'x'));
    fields.add_object_element (f);
    v.set_array_member ("fields", fields);
    try {
        yield c.graphql ("mutation UpdateContent { x }", "UpdateContent", v);
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.BAD_INPUT);
        assert_cmpstr (c.last_failure.field, CompareOperator.EQ, "title");
    }
    var anon = client (null);
    try {
        yield anon.graphql ("mutation", "DiscardDraft", new Json.Object ());
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.UNAUTHORIZED);
    }
}

async void graphql_mutation () throws Error {
    var c = client (null);
    c.session = good ();
    var v = new Json.Object ();
    v.set_int_member ("id", 161);
    v.set_int_member ("version", 5);
    v.set_int_member ("expectedVersion", 3);
    try {
        yield c.graphql ("mutation PublishDraft { x }", "PublishDraft", v);
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.CONFLICT);
    }
    v.set_int_member ("expectedVersion", 4);
    var d = yield c.graphql ("mutation PublishDraft { x }", "PublishDraft", v);
    assert_cmpstr (d.get_object_member ("publishDraft").get_string_member ("status"), CompareOperator.EQ, "PUBLISHED");
    var s = yield c.graphql ("query Session { x }", "Session", null);
    assert_false (s.get_object_member ("currentUser").get_boolean_member ("anonymous"));
}

async void upload () throws Error {
    var c = client (null);
    c.session = good ();
    FileIOStream io;
    var file = File.new_tmp ("exp-upload-XXXXXX.png", out io);
    yield file.replace_contents_async ("not really a png".data, null, false, FileCreateFlags.NONE, null, null);
    var v = new Json.Object ();
    v.set_null_member ("file");
    v.set_int_member ("parentId", 51);
    v.set_string_member ("alt", "A test");
    double last = 0;
    var d = yield c.graphql_upload ("mutation UploadImage { x }", "UploadImage", v, { "variables.file" }, { file }, { "image/png" },
                                    (f) => { last = f; });
    assert_cmpstr (d.get_object_member ("uploadImage").get_string_member ("status"), CompareOperator.EQ, "PUBLISHED");
    assert_true (last == 1.0);
    yield file.delete_async ();
}

async void site_check () throws Error {
    var http = new Soup.Session ();
    var v = yield Exp.SiteClient.check_site (http, base_url + "/");
    assert_cmpstr (v.kernel, CompareOperator.EQ, "6.0.15");
    try {
        yield Exp.SiteClient.check_site (http, base_url + "/disabled");
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.DISABLED);
    }
    try {
        yield Exp.SiteClient.check_site (http, base_url + "/plain");
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.NOT_EXPONENTIAL);
    }
    try {
        yield Exp.SiteClient.check_site (http, "http://127.0.0.1:9");
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.NETWORK);
    }
}

async void token_exchange () throws Error {
    var c = client (null);
    var form = new HashTable<string, string> (str_hash, str_equal);
    form.insert ("grant_type", "authorization_code");
    form.insert ("client_id", "exponential-app");
    form.insert ("code", "c1");
    form.insert ("redirect_uri", "earth.exponential.app:/oauth/callback");
    form.insert ("code_verifier", Exp.Pkce.new_verifier ());
    var s = yield c.token_request (form);
    assert_cmpstr (s.access_token, CompareOperator.EQ, "good");
    assert_cmpstr (s.refresh_token, CompareOperator.EQ, "r1");
    assert_true (s.expires_at > get_real_time () / 1000000 + 3000);
    form.insert ("code", "wrong");
    try {
        yield c.token_request (form);
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.BAD_INPUT);
    }
}

async void feature_set () throws Error {
    var c = client (null);
    c.session = good ();
    var n = yield c.operation ("GET", "/notifications/unread-count");
    assert_cmpint ((int) n.get_object ().get_int_member ("unread"), CompareOperator.EQ, 2);
    try {
        yield c.operation ("POST", "/cache/purge", null);
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.BAD_INPUT);
    }
    var caps = new Json.Parser ();
    caps.load_from_data ("{\"functions\":{\"content/create\":\"yes\",\"setup/managecache\":\"no\"}}");
}

async void models () throws Error {
    var c = client (null);
    var a = yield c.fetch ("/locations/61");
    var content = Exp.SiteClient.content (a.node);
    assert_cmpstr (content.name, CompareOperator.EQ, "Walking the Coast Path");
    assert_cmpstr (content.class_identifier, CompareOperator.EQ, "article");
    var p = Exp.SiteClient.page ((yield c.fetch ("/search?q=forest")).node);
    assert_cmpint ((int) p.total, CompareOperator.EQ, 1);
}
