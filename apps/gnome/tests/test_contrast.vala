// SPDX-License-Identifier: GPL-2.0-or-later
void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/contrast/ratio", () => {
        Exp.Rgb black, white;
        assert_true (Exp.Rgb.parse ("#000000", out black));
        assert_true (Exp.Rgb.parse ("FFFFFF", out white));
        assert_true (Math.fabs (Exp.Contrast.ratio (black, white) - 21.0) < 0.01);
        assert_true (Math.fabs (Exp.Contrast.ratio (white, white) - 1.0) < 0.001);
    });
    Test.add_func ("/contrast/parse", () => {
        Exp.Rgb c;
        assert_false (Exp.Rgb.parse ("blue", out c));
        assert_false (Exp.Rgb.parse ("#12345", out c));
        assert_false (Exp.Rgb.parse (null, out c));
        assert_true (Exp.Rgb.parse (" #1f5fd6 ", out c));
        assert_cmpstr (c.to_hex (), CompareOperator.EQ, "#1F5FD6");
    });
    Test.add_func ("/contrast/default-brand-unchanged", () => {
        Exp.Rgb p, w, r;
        Exp.Rgb.parse ("#1F5FD6", out p);
        Exp.Rgb.parse ("#FFFFFF", out w);
        assert_true (Exp.Contrast.shift (p, w, 4.5, out r));
        assert_cmpstr (r.to_hex (), CompareOperator.EQ, "#1F5FD6");
    });
    Test.add_func ("/contrast/pale-brand-darkened", () => {
        Exp.Rgb p, w, r;
        Exp.Rgb.parse ("#FFFF00", out p);
        Exp.Rgb.parse ("#FFFFFF", out w);
        assert_true (Exp.Contrast.shift (p, w, 4.5, out r));
        assert_true (Exp.Contrast.ratio (r, w) >= 4.5);
        assert_true (Exp.Contrast.luminance (r) < Exp.Contrast.luminance (p));
        // the same color as the build-time check (build-aux/brand_check.py)
        assert_cmpstr (r.to_hex (), CompareOperator.EQ, "#7F7A00");
    });
    Test.add_func ("/contrast/dark-surface-lightened", () => {
        Exp.Rgb p, d, r;
        Exp.Rgb.parse ("#1F5FD6", out p);
        Exp.Rgb.parse ("#0E1116", out d);
        assert_true (Exp.Contrast.shift (p, d, 4.5, out r));
        assert_true (Exp.Contrast.ratio (r, d) >= 4.5);
        assert_cmpstr (r.to_hex (), CompareOperator.EQ, "#3677F0");
    });
    Test.add_func ("/contrast/dark-primary-rule", () => {
        Exp.Rgb p, d, r;
        Exp.Rgb.parse ("#F15A28", out p);
        // design/tokens.json: color.dark.primary is brand.primary lightened by 45 % toward white
        assert_cmpstr (Exp.Contrast.lighten (p).to_hex (), CompareOperator.EQ, "#F7A489");
        Exp.Rgb.parse ("#0E1116", out d);
        assert_true (Exp.Contrast.shift (Exp.Contrast.lighten (p), d, 4.5, out r));
        assert_cmpstr (r.to_hex (), CompareOperator.EQ, "#F7A489");
    });
    Test.run ();
}
