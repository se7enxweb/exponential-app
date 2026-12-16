// SPDX-License-Identifier: GPL-2.0-or-later
Json.Array errors (string json) {
    var p = new Json.Parser ();
    try { p.load_from_data (json); } catch (Error e) { error (e.message); }
    return p.get_root ().get_array ();
}

void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/errors/http", () => {
        assert_true (Exp.Failure.from_http (0, null, null, null).kind == Exp.FailureKind.NETWORK);
        assert_true (Exp.Failure.from_http (401, """{"code":"expired_token"}""", null, null).kind == Exp.FailureKind.UNAUTHORIZED);
        assert_true (Exp.Failure.from_http (403, null, null, null).kind == Exp.FailureKind.FORBIDDEN);
        assert_true (Exp.Failure.from_http (404, """{"type":"about:blank","title":"Not found","status":404,"code":"not_found"}""", null, null).kind == Exp.FailureKind.NOT_FOUND);
        assert_true (Exp.Failure.from_http (404, """{"code":"DISABLED","title":"The content API is switched off"}""", null, null).kind == Exp.FailureKind.DISABLED);
        assert_true (Exp.Failure.from_http (409, null, null, null).kind == Exp.FailureKind.CONFLICT);
        assert_true (Exp.Failure.from_http (422, """{"code":"invalid","detail":"Name the tags to purge, or all: true."}""", null, null).kind == Exp.FailureKind.BAD_INPUT);
        var f = Exp.Failure.from_http (429, null, null, "30");
        assert_true (f.kind == Exp.FailureKind.RATE_LIMITED && f.retry_after == 30);
        assert_true ("30" in f.user_message ());
        var s = Exp.Failure.from_http (502, "<html>", "9ec7706373d6dfc4", null);
        assert_true (s.kind == Exp.FailureKind.SERVER);
        assert_true ("9ec7706373d6dfc4" in s.user_message ());
        var r = Exp.Failure.from_http (500, """{"code":"internal","requestId":"abc123"}""", null, null);
        assert_cmpstr (r.request_id, CompareOperator.EQ, "abc123");
    });
    Test.add_func ("/errors/graphql", () => {
        var f = Exp.Failure.from_graphql (errors ("""[{"message":"Field \"title\": the text is too long.","extensions":{"code":"BAD_USER_INPUT"}}]"""), null);
        assert_true (f.kind == Exp.FailureKind.BAD_INPUT);
        assert_cmpstr (f.field, CompareOperator.EQ, "title");
        assert_cmpstr (f.user_message (), CompareOperator.EQ, "Field \"title\": the text is too long.");
        f = Exp.Failure.from_graphql (errors ("""[{"message":"x","extensions":{"code":"CONFLICT"}}]"""), null);
        assert_true (f.kind == Exp.FailureKind.CONFLICT);
        f = Exp.Failure.from_graphql (errors ("""[{"message":"x","extensions":{"code":"FORBIDDEN"}}]"""), null);
        assert_true (f.kind == Exp.FailureKind.FORBIDDEN);
        f = Exp.Failure.from_graphql (errors ("""[{"message":"x","extensions":{"code":"UNAUTHENTICATED"}}]"""), null);
        assert_true (f.kind == Exp.FailureKind.UNAUTHORIZED);
        f = Exp.Failure.from_graphql (errors ("""[{"message":"x","extensions":{"code":"INTERNAL","requestId":"r1"}}]"""), null);
        assert_true (f.kind == Exp.FailureKind.SERVER && f.request_id == "r1");
        f = Exp.Failure.from_graphql (errors ("""[{"message":"Feature off","extensions":{"code":"DISABLED"}}]"""), null);
        assert_true (f.kind == Exp.FailureKind.DISABLED);
    });
    Test.add_func ("/errors/round-trip", () => {
        var e = Exp.Failure.from_http (403, null, null, null).to_error ();
        assert_true (e is Exp.AppError);
        assert_true (Exp.Failures.kind_of (e) == Exp.FailureKind.FORBIDDEN);
        assert_true (Exp.Failures.kind_of (new IOError.TIMED_OUT ("t")) == Exp.FailureKind.NETWORK);
        assert_true (Exp.Failures.kind_of (new FileError.NOENT ("x")) == Exp.FailureKind.UNKNOWN);
    });
    Test.run ();
}
