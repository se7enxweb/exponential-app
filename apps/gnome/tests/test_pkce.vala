// SPDX-License-Identifier: GPL-2.0-or-later
void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/pkce/rfc7636-appendix-b", () => {
        // RFC 7636, appendix B
        assert_cmpstr (Exp.Pkce.challenge ("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), CompareOperator.EQ,
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM");
    });
    Test.add_func ("/pkce/verifier", () => {
        var seen = new GenericSet<string> (str_hash, str_equal);
        for (int i = 0; i < 200; i++) {
            var v = Exp.Pkce.new_verifier ();
            assert_cmpint (v.length, CompareOperator.EQ, 64);
            assert_true (/^[A-Za-z0-9\-._~]{64}$/.match (v));
            assert_false (seen.contains (v));
            seen.add (v);
        }
    });
    Test.add_func ("/pkce/challenge-shape", () => {
        var c = Exp.Pkce.challenge (Exp.Pkce.new_verifier ());
        // an S256 challenge is 43 characters of base64url (the kernel's S256_CHALLENGE_PATTERN)
        assert_true (/^[A-Za-z0-9\-_]{43}$/.match (c));
    });
    Test.add_func ("/pkce/state", () => {
        var s = Exp.Pkce.new_state ();
        assert_cmpint (s.length, CompareOperator.EQ, 43);
        assert_false (s.contains ("=") || s.contains ("+") || s.contains ("/"));
        assert_cmpstr (s, CompareOperator.NE, Exp.Pkce.new_state ());
    });
    Test.add_func ("/pkce/base64url", () => {
        uint8[] d = { 0xfb, 0xff, 0xfe };
        assert_cmpstr (Exp.Pkce.base64url (d), CompareOperator.EQ, "-__-");
    });
    Test.run ();
}
