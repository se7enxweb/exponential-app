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

async Json.Object http_json (string method, string path, string? body) throws Error {
    var msg = new Soup.Message (method, base_url + path);
    if (body != null) msg.set_request_body_from_bytes ("application/json", new Bytes (body.data));
    var bytes = yield new Soup.Session ().send_and_read_async (msg, Priority.DEFAULT, null);
    var p = new Json.Parser ();
    p.load_from_data ((string) bytes.get_data (), (ssize_t) bytes.get_size ());
    return p.get_root ().get_object ();
}

async void control (string json) throws Error {
    yield http_json ("POST", "/_control", json);
}

async Json.Object stats () throws Error {
    return yield http_json ("GET", "/_stats", null);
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
    Test.add_func ("/client/oauth-discovery", () => { loop = new MainLoop (); oauth_discovery.begin ((o, r) => { try { oauth_discovery.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/loopback-any-port", () => { loop = new MainLoop (); loopback_any_port.begin ((o, r) => { try { loopback_any_port.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/refresh-single-flight", () => { loop = new MainLoop (); refresh_single_flight.begin ((o, r) => { try { refresh_single_flight.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/refresh-reuse-revokes", () => { loop = new MainLoop (); refresh_reuse.begin ((o, r) => { try { refresh_reuse.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/lists-revalidate", () => { loop = new MainLoop (); lists_revalidate.begin ((o, r) => { try { lists_revalidate.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/editorial-create-upload-publish", () => { loop = new MainLoop (); editorial_create.begin ((o, r) => { try { editorial_create.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/editorial-draft-editing", () => { loop = new MainLoop (); editorial_draft_editing.begin ((o, r) => { try { editorial_draft_editing.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/editorial-without-draft-editing", () => { loop = new MainLoop (); editorial_no_draft_editing.begin ((o, r) => { try { editorial_no_draft_editing.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/editorial-discard", () => { loop = new MainLoop (); editorial_discard.begin ((o, r) => { try { editorial_discard.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/resolve-old-kernel-requires-path", () => { loop = new MainLoop (); resolve_old_kernel.begin ((o, r) => { try { resolve_old_kernel.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/upload-too-large", () => { loop = new MainLoop (); upload_too_large.begin ((o, r) => { try { upload_too_large.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
    Test.add_func ("/client/my-drafts-merge", () => { loop = new MainLoop (); my_drafts.begin ((o, r) => { try { my_drafts.end (r); finish (r, null); } catch (Error e) { finish (r, e); } }); loop.run (); });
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
    yield control ("{\"reset\":true}");
    c.session = s;
    var a = yield c.fetch ("/version");
    assert_nonnull (a);
    assert_cmpstr (c.session.access_token, CompareOperator.EQ, "good");
    assert_cmpstr (c.session.refresh_token, CompareOperator.EQ, "r2");
    // a token 60 s before expiry is refreshed before the request; rotation: the newest refresh token is kept
    c.session.access_token = "expired";
    c.session.expires_at = get_real_time () / 1000000 + 30;
    yield c.fetch ("/classes");
    assert_cmpstr (c.session.access_token, CompareOperator.EQ, "good");
    assert_cmpstr (c.session.refresh_token, CompareOperator.EQ, "r3");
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
    assert_true (s.refresh_token.has_prefix ("r"));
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

async void oauth_discovery () throws Error {
    var c = client (null);
    var m = yield c.discover_oauth ();
    assert_true (m.from_server);
    assert_true (m.loopback_any_port);
    assert_true (m.refresh_token_rotation);
    assert_cmpstr (c.token_endpoint (), CompareOperator.EQ, base_url + "/api/auth/v1/oauth/token");
    var url = c.authorize_url ("http://127.0.0.1:50123/oauth/callback", "st", "ch");
    assert_true (url.has_prefix (base_url + "/oauth/authorize?response_type=code&client_id=exponential-app&redirect_uri=http%3A%2F%2F127.0.0.1%3A50123%2Foauth%2Fcallback&state=st&code_challenge=ch&code_challenge_method=S256&scope="));
    assert_true (url.has_suffix ("&scope="));
    // only the fallback address
    var legacy = client (null, base_url + "/legacy");
    var lm = yield legacy.discover_oauth ();
    assert_true (lm.from_server);
    assert_false (lm.loopback_any_port);
    // neither: the defaults of 6.0.15
    var none = client (null, base_url + "/nometa");
    var nm = yield none.discover_oauth ();
    assert_false (nm.from_server);
    assert_cmpstr (none.token_endpoint (), CompareOperator.EQ, base_url + "/nometa/api/auth/v1/oauth/token");
    assert_cmpstr (none.authorization_endpoint (), CompareOperator.EQ, base_url + "/nometa/oauth/authorize");
}

async void loopback_any_port () throws Error {
    var r = new Exp.LoopbackReceiver ();
    var redirect = r.start (0, "signed in");
    assert_true (redirect.has_prefix ("http://127.0.0.1:"));
    assert_false (redirect.has_prefix ("http://127.0.0.1:0/"));
    assert_false (redirect.contains (":47913/"));
    string? got = null;
    r.received.connect ((q) => got = q);
    var msg = new Soup.Message ("GET", redirect + "?code=c1&state=abc");
    yield new Soup.Session ().send_and_read_async (msg, Priority.DEFAULT, null);
    assert_cmpuint (msg.status_code, CompareOperator.EQ, 200);
    while (got == null) { Idle.add (loopback_any_port.callback); yield; }
    assert_cmpstr (got, CompareOperator.EQ, "code=c1&state=abc");
    // the token request repeats the same redirect, port included
    var c = client (null);
    var form = new HashTable<string, string> (str_hash, str_equal);
    form.insert ("grant_type", "authorization_code");
    form.insert ("client_id", "exponential-app");
    form.insert ("code", "c1");
    form.insert ("redirect_uri", redirect);
    form.insert ("code_verifier", Exp.Pkce.new_verifier ());
    var s = yield c.token_request (form);
    assert_cmpstr (s.access_token, CompareOperator.EQ, "good");
    r.stop ();
    // a fixed port when the site does not match any port
    var fixed = new Exp.LoopbackReceiver ();
    var port = 40000 + (int) (get_real_time () % 9000);
    assert_cmpstr (fixed.start ((uint16) port, "x"), CompareOperator.EQ, "http://127.0.0.1:%d/oauth/callback".printf (port));
    fixed.stop ();
}

async void refresh_single_flight () throws Error {
    yield control ("{\"reset\":true}");
    var c = client (null);
    var s = new Exp.Session ();
    s.site_id = "mock";
    s.access_token = "expired";
    s.refresh_token = "r1";
    s.expires_at = get_real_time () / 1000000 + 10; // expiring: every request wants a refresh
    c.session = s;
    int done = 0;
    Error? failed = null;
    string[] paths = { "/version", "/classes", "/locations/2", "/locations/61", "/search?q=forest" };
    foreach (var p in paths) {
        c.fetch.begin (p, null, (o, res) => {
            try { c.fetch.end (res); } catch (Error e) { failed = e; }
            done++;
        });
    }
    while (done < paths.length) { Timeout.add (20, refresh_single_flight.callback); yield; }
    if (failed != null) throw failed;
    var st = yield stats ();
    assert_cmpint ((int) st.get_int_member ("refreshes"), CompareOperator.EQ, 1);
    assert_cmpstr (c.session.refresh_token, CompareOperator.EQ, "r2");
}

async void refresh_reuse () throws Error {
    yield control ("{\"reset\":true}");
    var first = client (null);
    var s = new Exp.Session ();
    s.site_id = "mock";
    s.access_token = "expired";
    s.refresh_token = "r1";
    s.expires_at = get_real_time () / 1000000 + 3000;
    first.session = s;
    yield first.fetch ("/version");
    assert_cmpstr (first.session.refresh_token, CompareOperator.EQ, "r2");
    // the used-up r1 comes back (a copy): the site revokes the sign-in, the app signs out
    var copy = client (memory_cache ());
    var s2 = new Exp.Session ();
    s2.site_id = "mock";
    s2.access_token = "expired";
    s2.refresh_token = "r1";
    s2.expires_at = get_real_time () / 1000000 + 3000;
    copy.session = s2;
    bool lost = false;
    copy.session_lost.connect (() => lost = true);
    try {
        yield copy.fetch ("/classes");
        assert_not_reached ();
    } catch (Error e) {
        // the refresh was refused (invalid_grant), so the request ends unauthorized
        var k = Exp.Failures.kind_of (e);
        assert_true (k == Exp.FailureKind.UNAUTHORIZED || k == Exp.FailureKind.BAD_INPUT);
    }
    assert_true (lost);
    assert_null (copy.session);
    // revoked for everyone: the newest token r2 no longer works either
    first.session.access_token = "expired";
    first.session.expires_at = get_real_time () / 1000000 + 10;
    try {
        yield first.fetch ("/locations/2");
        assert_not_reached ();
    } catch (Error e) {
    }
    assert_null (first.session);
}

async void lists_revalidate () throws Error {
    var c = client (memory_cache ());
    string[] lists = { "/locations/2/children?limit=25", "/search?q=walking", "/classes" };
    foreach (var p in lists) yield c.fetch (p);
    var before = (yield stats ()).get_int_member ("notModified");
    foreach (var p in lists) {
        var a = yield c.fetch (p);
        assert_nonnull (a.node);
    }
    var after = (yield stats ()).get_int_member ("notModified");
    assert_cmpint ((int) (after - before), CompareOperator.EQ, lists.length);
}

// The mock answers /resolve like a kernel before 6.0.15: without path it is a 400 "path is required".
async void resolve_old_kernel () throws Error {
    var c = client (memory_cache ());
    var p = Exp.SiteClient.resolve_path ("/");
    assert_true (p.contains ("urlAlias=%2F") && p.contains ("path=%2F"));
    var a = yield c.fetch (p);
    assert_nonnull (a.node);
    var missing = false;
    try { yield c.fetch (Exp.SiteClient.resolve_path ("/missing")); } catch (Error e) { missing = true; }
    assert_true (missing);
}

Exp.Capabilities editorial_caps (Exp.SiteClient c) throws Error {
    var caps = new Exp.Capabilities ();
    caps.editorial = true;
    return caps;
}

async Exp.DraftSaver saver (Exp.SiteClient c, bool draft_editing) throws Error {
    yield control ("{\"draftEditing\":%s,\"maxUploadSize\":4096}".printf (draft_editing ? "true" : "false"));
    var caps = editorial_caps (c);
    caps.read_editorial_capabilities (yield c.operation ("GET", "/editorial/capabilities"));
    assert_true (caps.draft_editing == draft_editing);
    assert_cmpint ((int) caps.max_upload_size, CompareOperator.EQ, 4096);
    string doc;
    FileUtils.get_contents (Environment.get_variable ("CONTENT_GRAPHQL"), out doc);
    var store = new Exp.Store (Path.build_filename (Environment.get_tmp_dir (), "exp-test-%d.json".printf ((int) Random.next_int ())));
    return new Exp.DraftSaver (c, caps, store, doc);
}

Exp.FieldInput text_field (string id, string value) {
    var f = new Exp.FieldInput ();
    f.identifier = id;
    f.value = value;
    return f;
}

async File temp_file (int size) throws Error {
    FileIOStream io;
    var file = File.new_tmp ("exp-upload-XXXXXX.png", out io);
    yield file.replace_contents_async (string.nfill (size, 'x').data, null, false, FileCreateFlags.NONE, null, null);
    return file;
}

async void editorial_create () throws Error {
    var c = client (null);
    c.session = good ();
    var s = yield saver (c, false);
    yield control ("{\"reset\":true}");
    var d = new Exp.DraftRef ();
    d.local_id = "abc";
    d.site_id = "mock";
    d.parent_location_id = 2;
    d.class_identifier = "article";
    d.language = "eng-GB";
    d.name = "";
    d.local_only = true;
    var fields = new GenericArray<Exp.FieldInput> ();
    fields.add (text_field ("title", "A new article"));
    var img = text_field ("image", "A gull above the waves");
    img.file = yield temp_file (100);
    img.mime = "image/png";
    fields.add (img);
    var r = yield s.save (d, fields, true);
    assert_cmpstr (r.get_string_member ("status"), CompareOperator.EQ, "PUBLISHED");
    assert_cmpint ((int) d.content_id, CompareOperator.EQ, 170);
    assert_cmpint ((int) r.get_int_member ("nodeId"), CompareOperator.EQ, 70);
    assert_false (d.local_only);
    var st = yield stats ();
    // create, sign, commit, publish through REST; the bytes by PUT without the key; the alternative text committed
    var ed = st.get_array_member ("editorial");
    assert_cmpstr (ed.get_string_element (0), CompareOperator.EQ, "/editorial/content");
    assert_cmpstr (ed.get_string_element (1), CompareOperator.EQ, "/media/uploads");
    assert_true (ed.get_string_element (2).has_suffix ("/commit"));
    assert_cmpstr (ed.get_string_element (3), CompareOperator.EQ, "/editorial/objects/170/versions/1/publish");
    assert_cmpint ((int) st.get_int_member ("puts"), CompareOperator.EQ, 1);
    assert_cmpstr (st.get_string_member ("commitText"), CompareOperator.EQ, "A gull above the waves");
    assert_cmpint ((int) st.get_array_member ("graphql").get_length (), CompareOperator.EQ, 0);
    yield img.file.delete_async ();
}

Exp.DraftRef existing () {
    var d = new Exp.DraftRef ();
    d.local_id = "e1";
    d.site_id = "mock";
    d.content_id = 161;
    d.language = "eng-GB";
    d.class_identifier = "article";
    d.name = "Walking the Coast Path";
    return d;
}

async void editorial_draft_editing () throws Error {
    var c = client (null);
    c.session = good ();
    var s = yield saver (c, true);
    yield control ("{\"reset\":true}");
    var d = existing ();
    var fields = new GenericArray<Exp.FieldInput> ();
    fields.add (text_field ("title", "Walking the Coast Path, again"));
    var r = yield s.save (d, fields, false);
    assert_cmpstr (r.get_string_member ("status"), CompareOperator.EQ, "DRAFT");
    assert_cmpint ((int) d.version, CompareOperator.EQ, 6);
    var st = yield stats ();
    assert_cmpstr (st.get_array_member ("editorial").get_string_element (0), CompareOperator.EQ, "/editorial/objects/161/drafts");
    assert_cmpstr (st.get_array_member ("graphql").get_string_element (0), CompareOperator.EQ, "UpdateDraft");
    // a second save writes into the same draft, no new one
    yield s.save (d, fields, false);
    st = yield stats ();
    assert_cmpint ((int) st.get_array_member ("editorial").get_length (), CompareOperator.EQ, 1);
    var p = yield s.publish_draft (d, 0);
    assert_cmpstr (p.get_string_member ("status"), CompareOperator.EQ, "PUBLISHED");
}

async void editorial_no_draft_editing () throws Error {
    var c = client (null);
    c.session = good ();
    var s = yield saver (c, false);
    yield control ("{\"reset\":true}");
    var d = existing ();
    var fields = new GenericArray<Exp.FieldInput> ();
    fields.add (text_field ("title", "Walking the Coast Path, again"));
    yield s.save (d, fields, false);
    var st = yield stats ();
    // no updateDraft attempt: the site said draftEditing is off
    assert_cmpstr (st.get_array_member ("graphql").get_string_element (0), CompareOperator.EQ, "UpdateContent");
    assert_cmpint ((int) st.get_array_member ("graphql").get_length (), CompareOperator.EQ, 1);
    assert_cmpint ((int) d.version, CompareOperator.EQ, 5);
}

async void editorial_discard () throws Error {
    var c = client (null);
    c.session = good ();
    var s = yield saver (c, false);
    yield control ("{\"reset\":true}");
    var d = existing ();
    d.version = 6;
    yield s.discard (d);
    var st = yield stats ();
    assert_cmpstr (st.get_array_member ("editorial").get_string_element (0), CompareOperator.EQ, "/editorial/objects/161/versions/6/discard");
    assert_cmpint ((int) st.get_array_member ("graphql").get_length (), CompareOperator.EQ, 0);
}

async void upload_too_large () throws Error {
    var c = client (null);
    c.session = good ();
    var s = yield saver (c, false);
    yield control ("{\"reset\":true}");
    var d = existing ();
    var img = text_field ("image", "alt");
    img.file = yield temp_file (5000);
    img.mime = "image/png";
    var fields = new GenericArray<Exp.FieldInput> ();
    fields.add (img);
    try {
        yield s.save (d, fields, false);
        assert_not_reached ();
    } catch (Error e) {
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.BAD_INPUT);
        assert_cmpstr (c.last_failure.field, CompareOperator.EQ, "image");
    }
    var st = yield stats ();
    // refused before anything was written
    assert_cmpint ((int) st.get_array_member ("editorial").get_length (), CompareOperator.EQ, 0);
    assert_cmpint ((int) st.get_array_member ("graphql").get_length (), CompareOperator.EQ, 0);
    yield img.file.delete_async ();
}

async void my_drafts () throws Error {
    var c = client (null);
    c.session = good ();
    var store = new Exp.Store (Path.build_filename (Environment.get_tmp_dir (), "exp-drafts-%d.json".printf ((int) Random.next_int ())));
    var mine = existing ();
    mine.version = 6;
    mine.modified = 1;
    mine.name = "";
    store.drafts.add (mine);
    var local = existing ();
    local.local_id = "only-here";
    local.content_id = 0;
    local.local_only = true;
    local.name = "Not saved yet";
    local.modified = get_real_time () / 1000000;
    store.drafts.add (local);
    var page = yield c.operation ("GET", "/editorial/my-drafts?limit=100");
    var merged = store.merge_server_drafts ("mock", page);
    // 161/6 once (with the site's name and time), 162/2 from the site, the local one
    assert_cmpint ((int) merged.length, CompareOperator.EQ, 3);
    assert_cmpstr (merged[0].name, CompareOperator.EQ, "Not saved yet");
    int seen161 = 0;
    foreach (var d in merged.data) {
        if (d.content_id == 161) { seen161++; assert_cmpstr (d.name, CompareOperator.EQ, "Walking the Coast Path"); assert_true (d.modified > 1); }
        if (d.content_id == 162) { assert_cmpint ((int) d.version, CompareOperator.EQ, 2); assert_false (d.local_only); }
    }
    assert_cmpint (seen161, CompareOperator.EQ, 1);
    // nothing was saved
    assert_cmpint ((int) store.drafts.length, CompareOperator.EQ, 2);
}
