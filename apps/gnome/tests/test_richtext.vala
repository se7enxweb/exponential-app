// SPDX-License-Identifier: GPL-2.0-or-later
using Exp.RichText;

void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/richtext/paragraphs-headings", () => {
        var b = parse ("<h2>Title</h2>\n<p>Hello <strong>bold</strong> and <em>it</em>.</p><p>  </p><h4>Small</h4>");
        assert_cmpint (b.length, CompareOperator.EQ, 3);
        assert_true (b[0].kind == BlockKind.HEADING && b[0].level == 2);
        assert_cmpstr (b[0].plain_text (), CompareOperator.EQ, "Title");
        assert_cmpstr (b[1].plain_text (), CompareOperator.EQ, "Hello bold and it.");
        assert_cmpstr (b[1].markup (), CompareOperator.EQ, "Hello <b>bold</b> and <i>it</i>.");
        assert_true (b[2].level == 4);
    });
    Test.add_func ("/richtext/lists", () => {
        var b = parse ("<ul><li>a</li><li>b<ol><li>one</li><li>two</li></ol></li></ul>");
        assert_cmpint (b.length, CompareOperator.EQ, 4);
        assert_true (b[0].kind == BlockKind.LIST_ITEM && !b[0].ordered && b[0].level == 1);
        assert_true (b[2].ordered && b[2].number == 1 && b[2].level == 2);
        assert_true (b[3].number == 2);
    });
    Test.add_func ("/richtext/links-entities", () => {
        var b = parse ("<p>See <a href=\"https://exponential.earth/?a=1&amp;b=2\">the &lt;site&gt;</a> &amp; more&nbsp;&#8212;&#x263A;</p>");
        assert_cmpint (b.length, CompareOperator.EQ, 1);
        var link = b[0].spans[1];
        assert_cmpstr (link.href, CompareOperator.EQ, "https://exponential.earth/?a=1&b=2");
        assert_cmpstr (link.text, CompareOperator.EQ, "the <site>");
        assert_true ("<a href=\"https://exponential.earth/?a=1&amp;b=2\">the &lt;site&gt;</a>" in b[0].markup ());
        assert_true (b[0].plain_text ().has_suffix ("& more —☺"));
    });
    Test.add_func ("/richtext/quote-pre-hr", () => {
        var b = parse ("<blockquote><p>Quoted</p></blockquote><pre>a  b\n c</pre><hr/><p>after</p>");
        assert_cmpint (b.length, CompareOperator.EQ, 4);
        assert_true (b[0].quote_depth == 1);
        assert_true (b[1].kind == BlockKind.PRE);
        assert_cmpstr (b[1].plain_text (), CompareOperator.EQ, "a  b\n c");
        assert_true (b[2].kind == BlockKind.RULE);
    });
    Test.add_func ("/richtext/table", () => {
        var b = parse ("<table><thead><tr><th>A</th><th>B</th></tr></thead><tbody><tr><td>1</td><td><b>2</b></td></tr></tbody></table>");
        assert_cmpint (b.length, CompareOperator.EQ, 1);
        assert_true (b[0].kind == BlockKind.TABLE && b[0].header_row);
        assert_cmpint (b[0].rows.length, CompareOperator.EQ, 2);
        assert_cmpstr (b[0].rows[1][1], CompareOperator.EQ, "2");
    });
    Test.add_func ("/richtext/image-figure", () => {
        var b = parse ("<figure><img src=\"/var/site/storage/images/a.jpg\" alt=\"A dog\"><figcaption>Our dog</figcaption></figure>");
        assert_cmpint (b.length, CompareOperator.EQ, 2);
        assert_true (b[0].kind == BlockKind.IMAGE);
        assert_cmpstr (b[0].src, CompareOperator.EQ, "/var/site/storage/images/a.jpg");
        assert_cmpstr (b[0].alt, CompareOperator.EQ, "A dog");
        assert_true (b[1].kind == BlockKind.CAPTION);
    });
    Test.add_func ("/richtext/unknown-and-unsafe", () => {
        var b = parse ("<custom foo=\"x\">Text <span>inside</span></custom><script>alert(1)</script><style>p{}</style><!-- c --><p>end</p>");
        assert_cmpint (b.length, CompareOperator.EQ, 2);
        assert_cmpstr (b[0].plain_text (), CompareOperator.EQ, "Text inside");
        assert_cmpstr (b[1].plain_text (), CompareOperator.EQ, "end");
    });
    Test.add_func ("/richtext/line-breaks-and-empty", () => {
        var b = parse ("<p>one<br>two</p>");
        assert_cmpstr (b[0].plain_text (), CompareOperator.EQ, "one\ntwo");
        assert_cmpint (parse (null).length, CompareOperator.EQ, 0);
        assert_cmpint (parse ("").length, CompareOperator.EQ, 0);
        assert_cmpint (parse ("plain text only").length, CompareOperator.EQ, 1);
    });
    Test.run ();
}
