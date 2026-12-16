// SPDX-License-Identifier: GPL-2.0-or-later
// One case per Core datatype of spec 9, in the string formats of the kernel (doc/eng-us/headless/datatypes.md).
void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/fieldvalue/core-list", () => {
        foreach (var d in new string[] { "ezstring", "eztext", "ezxmltext", "ezinteger", "ezfloat", "ezboolean", "ezdate",
                 "ezdatetime", "eztime", "ezemail", "ezurl", "ezimage", "ezbinaryfile", "ezselection", "ezobjectrelation",
                 "ezobjectrelationlist", "ezkeyword" })
            assert_true (Exp.FieldValue.is_core (d));
        assert_false (Exp.FieldValue.is_core ("ezmatrix"));
        assert_true ("ezuser" in Exp.FieldValue.HIDDEN && "ezpassword" in Exp.FieldValue.HIDDEN);
    });
    Test.add_func ("/fieldvalue/ezstring-eztext-ezemail", () => {
        assert_null (Exp.FieldValue.validate ("ezstring", "Hello", true));
        assert_nonnull (Exp.FieldValue.validate ("ezstring", "  ", true));
        assert_null (Exp.FieldValue.validate ("eztext", "", false));
        assert_true (Exp.FieldValue.email_valid ("ada@example.org"));
        assert_true (Exp.FieldValue.email_valid (""));
        assert_false (Exp.FieldValue.email_valid ("ada@example"));
        assert_false (Exp.FieldValue.email_valid ("a da@example.org"));
        assert_nonnull (Exp.FieldValue.validate ("ezemail", "nope", false));
    });
    Test.add_func ("/fieldvalue/ezinteger", () => {
        assert_cmpstr (Exp.FieldValue.integer ("42"), CompareOperator.EQ, "42");
        assert_cmpstr (Exp.FieldValue.integer (" -7 "), CompareOperator.EQ, "-7");
        assert_cmpstr (Exp.FieldValue.integer ("+3"), CompareOperator.EQ, "3");
        assert_cmpstr (Exp.FieldValue.integer (""), CompareOperator.EQ, "");
        assert_null (Exp.FieldValue.integer ("4.2"));
        assert_null (Exp.FieldValue.integer ("12a"));
        assert_nonnull (Exp.FieldValue.validate ("ezinteger", "x", false));
    });
    Test.add_func ("/fieldvalue/ezfloat", () => {
        assert_cmpstr (Exp.FieldValue.decimal ("3.5"), CompareOperator.EQ, "3.5");
        assert_cmpstr (Exp.FieldValue.decimal ("3,5"), CompareOperator.EQ, "3.5");
        assert_cmpstr (Exp.FieldValue.decimal ("1.234,5"), CompareOperator.EQ, "1234.5");
        assert_cmpstr (Exp.FieldValue.decimal ("1,234.5"), CompareOperator.EQ, "1234.5");
        assert_cmpstr (Exp.FieldValue.decimal ("-0.25"), CompareOperator.EQ, "-0.25");
        assert_cmpstr (Exp.FieldValue.decimal (""), CompareOperator.EQ, "");
        assert_null (Exp.FieldValue.decimal ("abc"));
        assert_null (Exp.FieldValue.decimal ("1e999"));
    });
    Test.add_func ("/fieldvalue/ezboolean", () => {
        assert_cmpstr (Exp.FieldValue.boolean (true), CompareOperator.EQ, "1");
        assert_cmpstr (Exp.FieldValue.boolean (false), CompareOperator.EQ, "0");
        assert_null (Exp.FieldValue.validate ("ezboolean", "0", true));
    });
    Test.add_func ("/fieldvalue/dates", () => {
        var utc = new TimeZone.utc ();
        assert_cmpstr (Exp.FieldValue.date (2026, 10, 29, utc), CompareOperator.EQ, "1793232000");
        assert_cmpstr (Exp.FieldValue.datetime (new DateTime (utc, 2026, 10, 29, 9, 15, 0)), CompareOperator.EQ, "1793265300");
        assert_cmpstr (Exp.FieldValue.time (13, 45), CompareOperator.EQ, "13:45");
        assert_cmpstr (Exp.FieldValue.time (7, 5), CompareOperator.EQ, "07:05");
        assert_cmpstr (Exp.FieldValue.time (30, 99), CompareOperator.EQ, "23:59");
    });
    Test.add_func ("/fieldvalue/ezurl", () => {
        assert_cmpstr (Exp.FieldValue.url ("https://exponential.earth", ""), CompareOperator.EQ, "https://exponential.earth");
        assert_cmpstr (Exp.FieldValue.url (" https://exponential.earth ", "Exponential"), CompareOperator.EQ, "https://exponential.earth|Exponential");
        assert_cmpstr (Exp.FieldValue.url ("mailto:a@b.org", "a|b"), CompareOperator.EQ, "mailto:a@b.org|a/b");
        assert_null (Exp.FieldValue.url ("javascript:alert(1)", ""));
        assert_cmpstr (Exp.FieldValue.url ("", "x"), CompareOperator.EQ, "");
    });
    Test.add_func ("/fieldvalue/ezselection", () => {
        assert_cmpstr (Exp.FieldValue.selection ({ "Red", "Blue" }), CompareOperator.EQ, "Red|Blue");
        assert_cmpstr (Exp.FieldValue.selection ({ "A|B" }), CompareOperator.EQ, "AB");
        assert_cmpstr (Exp.FieldValue.selection ({}), CompareOperator.EQ, "");
    });
    Test.add_func ("/fieldvalue/relations", () => {
        assert_cmpstr (Exp.FieldValue.relation (57), CompareOperator.EQ, "57");
        assert_cmpstr (Exp.FieldValue.relation (0), CompareOperator.EQ, "");
        assert_cmpstr (Exp.FieldValue.relation_list ({ 57, 58, 0, 59 }), CompareOperator.EQ, "57-58-59");
        assert_cmpstr (Exp.FieldValue.relation_list ({}), CompareOperator.EQ, "");
    });
    Test.add_func ("/fieldvalue/ezkeyword", () => {
        assert_cmpstr (Exp.FieldValue.keywords ({ " running", "fitness ", "", "running", "a,b" }), CompareOperator.EQ, "running, fitness, a b");
        var w = Exp.FieldValue.split_keywords ("a, b,c ,");
        assert_cmpint (w.length, CompareOperator.EQ, 3);
        assert_cmpstr (w[2], CompareOperator.EQ, "c");
    });
    Test.add_func ("/fieldvalue/files", () => {
        assert_true (Exp.FieldValue.is_file ("ezimage") && Exp.FieldValue.is_file ("ezbinaryfile") && Exp.FieldValue.is_file ("ezmedia"));
        assert_false (Exp.FieldValue.is_file ("ezstring"));
        // a required file field is checked by the editor (it knows whether a file was chosen), not by its value
        assert_null (Exp.FieldValue.validate ("ezimage", "", true));
    });
    Test.run ();
}
