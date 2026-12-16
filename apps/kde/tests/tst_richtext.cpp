// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "core/richtext.h"

#include <QTest>

using namespace Exp;

class RichTextTest : public QObject
{
    Q_OBJECT

    static QVariantMap block(const QVariantList &blocks, int i) { return blocks.value(i).toMap(); }

private Q_SLOTS:
    void paragraphsAndHeadings()
    {
        const auto b = RichText::toBlocks(QStringLiteral("<h2>Title</h2><p>One <strong>bold</strong> and <em>it</em>.</p><p>Two<br>lines</p>"));
        QCOMPARE(b.size(), 3);
        QCOMPARE(block(b, 0).value(QStringLiteral("type")).toString(), QStringLiteral("heading"));
        QCOMPARE(block(b, 0).value(QStringLiteral("level")).toInt(), 2);
        QCOMPARE(block(b, 1).value(QStringLiteral("html")).toString(), QStringLiteral("One <b>bold</b> and <i>it</i>."));
        QCOMPARE(block(b, 2).value(QStringLiteral("html")).toString(), QStringLiteral("Two<br/>lines"));
    }
    void lists()
    {
        const auto b = RichText::toBlocks(QStringLiteral("<ol><li>A</li><li>B<ul><li>B1</li></ul></li><li><p>C</p></li></ol>"));
        QCOMPARE(b.size(), 1);
        const auto list = block(b, 0);
        QCOMPARE(list.value(QStringLiteral("type")).toString(), QStringLiteral("list"));
        QVERIFY(list.value(QStringLiteral("ordered")).toBool());
        const auto items = list.value(QStringLiteral("items")).toList();
        QCOMPARE(items.size(), 4);
        QCOMPARE(items.at(2).toMap().value(QStringLiteral("html")).toString(), QStringLiteral("B1"));
        QCOMPARE(items.at(2).toMap().value(QStringLiteral("depth")).toInt(), 1);
        QCOMPARE(items.at(3).toMap().value(QStringLiteral("html")).toString(), QStringLiteral("C"));
    }
    void implicitClosing()
    {
        // HTML as editors write it: unclosed <p> and <li>
        const auto b = RichText::toBlocks(QStringLiteral("<p>One<p>Two<ul><li>a<li>b</ul>"));
        QCOMPARE(b.size(), 3);
        QCOMPARE(block(b, 1).value(QStringLiteral("html")).toString(), QStringLiteral("Two"));
        QCOMPARE(block(b, 2).value(QStringLiteral("items")).toList().size(), 2);
    }
    void quotePreTable()
    {
        const auto b = RichText::toBlocks(QStringLiteral("<blockquote><p>Q1</p><p>Q2</p></blockquote><pre>a  b\n c</pre>"
                                                         "<table><thead><tr><th>H</th></tr></thead><tbody><tr><td>1</td></tr><tr><td>2</td></tr></tbody></table><hr>"));
        QCOMPARE(b.size(), 4);
        QCOMPARE(block(b, 0).value(QStringLiteral("html")).toString(), QStringLiteral("Q1<br/>Q2"));
        QCOMPARE(block(b, 1).value(QStringLiteral("text")).toString(), QStringLiteral("a  b\n c"));
        const auto rows = block(b, 2).value(QStringLiteral("rows")).toList();
        QCOMPARE(rows.size(), 3);
        QVERIFY(rows.at(0).toList().at(0).toMap().value(QStringLiteral("header")).toBool());
        QCOMPARE(block(b, 3).value(QStringLiteral("type")).toString(), QStringLiteral("hr"));
    }
    void imagesAndLinks()
    {
        const auto b = RichText::toBlocks(QStringLiteral("<figure><img src=\"/var/a.jpg\" alt=\"A &amp; B\"><figcaption>Cap</figcaption></figure>"
                                                         "<p><a href=\"/about\">About</a> <a href=\"javascript:alert(1)\">x</a></p>"),
                                          QStringLiteral("https://site.example/de"));
        QCOMPARE(b.size(), 2);
        QCOMPARE(block(b, 0).value(QStringLiteral("type")).toString(), QStringLiteral("image"));
        QCOMPARE(block(b, 0).value(QStringLiteral("src")).toString(), QStringLiteral("https://site.example/var/a.jpg"));
        QCOMPARE(block(b, 0).value(QStringLiteral("alt")).toString(), QStringLiteral("A & B"));
        QCOMPARE(block(b, 0).value(QStringLiteral("caption")).toString(), QStringLiteral("Cap"));
        const auto html = block(b, 1).value(QStringLiteral("html")).toString();
        QVERIFY(html.contains(QStringLiteral("<a href=\"https://site.example/about\">About</a>")));
        QVERIFY(!html.contains(QStringLiteral("javascript")));
        QVERIFY(html.endsWith(QStringLiteral("x")));
    }
    void unknownTagsAndEscaping()
    {
        const auto b = RichText::toBlocks(QStringLiteral("<custom-tag>Kept <span class=x>text</span></custom-tag><script>alert(1)</script>"
                                                         "<style>p{}</style><p>&lt;b&gt; &#252;&nbsp;&#x2013;</p>"));
        QCOMPARE(b.size(), 2);
        QCOMPARE(block(b, 0).value(QStringLiteral("html")).toString(), QStringLiteral("Kept text"));
        QCOMPARE(block(b, 1).value(QStringLiteral("html")).toString(), QStringLiteral("&lt;b&gt; ü") + QChar(0xA0) + QStringLiteral("–"));
    }
    void inlineFormats()
    {
        const auto b = RichText::toBlocks(QStringLiteral("<p><u>u</u><s>s</s><del>d</del><code>c</code><font color=red>f</font></p>"));
        QCOMPARE(block(b, 0).value(QStringLiteral("html")).toString(), QStringLiteral("<u>u</u><s>s</s><s>d</s><code>c</code>f"));
    }
    void plainText()
    {
        QCOMPARE(RichText::plainText(QStringLiteral("<h1>A</h1><p>B&amp;C</p><ul><li>D</li></ul>")), QStringLiteral("A B&C D"));
    }
    void emptyAndBroken()
    {
        QVERIFY(RichText::toBlocks(QString()).isEmpty());
        QVERIFY(RichText::toBlocks(QStringLiteral("<p></p><p> </p>")).isEmpty());
        const auto b = RichText::toBlocks(QStringLiteral("<p>open <b>bold"));
        QCOMPARE(block(b, 0).value(QStringLiteral("html")).toString(), QStringLiteral("open <b>bold</b>"));
        QCOMPARE(RichText::toBlocks(QStringLiteral("text < 5 and <")).size(), 1);
    }
};

QTEST_GUILESS_MAIN(RichTextTest)
#include "tst_richtext.moc"
