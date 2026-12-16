// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "richtext.h"

#include <QHash>
#include <QSet>
#include <QUrl>
#include <functional>
#include <memory>
#include <vector>

namespace Exp::RichText {

namespace {

struct Node {
    QString tag; // empty = text node
    QString text;
    QHash<QString, QString> attrs;
    std::vector<std::unique_ptr<Node>> children;
    Node *parent = nullptr;
};

const QSet<QString> &voidTags()
{
    static const QSet<QString> s = {QStringLiteral("br"), QStringLiteral("hr"), QStringLiteral("img"), QStringLiteral("input"),
                                    QStringLiteral("meta"), QStringLiteral("link"), QStringLiteral("source"), QStringLiteral("wbr"),
                                    QStringLiteral("col"), QStringLiteral("embed")};
    return s;
}

const QSet<QString> &blockTags()
{
    static const QSet<QString> s = {QStringLiteral("p"), QStringLiteral("div"), QStringLiteral("h1"), QStringLiteral("h2"),
                                    QStringLiteral("h3"), QStringLiteral("h4"), QStringLiteral("h5"), QStringLiteral("h6"),
                                    QStringLiteral("ul"), QStringLiteral("ol"), QStringLiteral("blockquote"), QStringLiteral("pre"),
                                    QStringLiteral("table"), QStringLiteral("figure"), QStringLiteral("hr"), QStringLiteral("section"),
                                    QStringLiteral("article"), QStringLiteral("header"), QStringLiteral("footer"), QStringLiteral("aside")};
    return s;
}

QString decodeEntities(const QString &s)
{
    if (!s.contains(QLatin1Char('&')))
        return s;
    static const QHash<QString, QString> named = {
        {QStringLiteral("amp"), QStringLiteral("&")},     {QStringLiteral("lt"), QStringLiteral("<")},
        {QStringLiteral("gt"), QStringLiteral(">")},      {QStringLiteral("quot"), QStringLiteral("\"")},
        {QStringLiteral("apos"), QStringLiteral("'")},    {QStringLiteral("nbsp"), QString(QChar(0xA0))},
        {QStringLiteral("ndash"), QString(QChar(0x2013))}, {QStringLiteral("mdash"), QString(QChar(0x2014))},
        {QStringLiteral("hellip"), QString(QChar(0x2026))}, {QStringLiteral("laquo"), QString(QChar(0xAB))},
        {QStringLiteral("raquo"), QString(QChar(0xBB))},  {QStringLiteral("bdquo"), QString(QChar(0x201E))},
        {QStringLiteral("ldquo"), QString(QChar(0x201C))}, {QStringLiteral("rdquo"), QString(QChar(0x201D))},
        {QStringLiteral("lsquo"), QString(QChar(0x2018))}, {QStringLiteral("rsquo"), QString(QChar(0x2019))},
        {QStringLiteral("auml"), QStringLiteral("ä")},    {QStringLiteral("ouml"), QStringLiteral("ö")},
        {QStringLiteral("uuml"), QStringLiteral("ü")},    {QStringLiteral("Auml"), QStringLiteral("Ä")},
        {QStringLiteral("Ouml"), QStringLiteral("Ö")},    {QStringLiteral("Uuml"), QStringLiteral("Ü")},
        {QStringLiteral("szlig"), QStringLiteral("ß")},   {QStringLiteral("euro"), QStringLiteral("€")},
        {QStringLiteral("copy"), QStringLiteral("©")},    {QStringLiteral("reg"), QStringLiteral("®")},
    };
    QString out;
    out.reserve(s.size());
    for (qsizetype i = 0; i < s.size(); ++i) {
        if (s.at(i) == QLatin1Char('&')) {
            const auto semi = s.indexOf(QLatin1Char(';'), i);
            if (semi > i && semi - i <= 10) {
                const auto name = s.mid(i + 1, semi - i - 1);
                if (name.startsWith(QLatin1Char('#'))) {
                    bool ok = false;
                    const uint cp = name.startsWith(QStringLiteral("#x"), Qt::CaseInsensitive) ? name.mid(2).toUInt(&ok, 16)
                                                                                             : name.mid(1).toUInt(&ok, 10);
                    if (ok && cp > 0 && cp < 0x110000) {
                        const char32_t c = cp;
                        out += QString::fromUcs4(&c, 1);
                        i = semi;
                        continue;
                    }
                } else if (named.contains(name)) {
                    out += named.value(name);
                    i = semi;
                    continue;
                }
            }
        }
        out += s.at(i);
    }
    return out;
}

std::unique_ptr<Node> parse(const QString &html)
{
    auto root = std::make_unique<Node>();
    root->tag = QStringLiteral("#root");
    Node *cur = root.get();
    const auto close = [&](const QString &tag) {
        for (Node *n = cur; n && n != root.get(); n = n->parent) {
            if (n->tag == tag) {
                cur = n->parent;
                return;
            }
        }
    };
    const auto addText = [&](const QString &t) {
        if (t.isEmpty())
            return;
        auto node = std::make_unique<Node>();
        node->text = decodeEntities(t);
        node->parent = cur;
        cur->children.push_back(std::move(node));
    };

    qsizetype i = 0;
    const qsizetype n = html.size();
    while (i < n) {
        const auto lt = html.indexOf(QLatin1Char('<'), i);
        if (lt < 0) {
            addText(html.mid(i));
            break;
        }
        addText(html.mid(i, lt - i));
        if (html.mid(lt, 4) == QStringLiteral("<!--")) {
            const auto end = html.indexOf(QStringLiteral("-->"), lt + 4);
            i = end < 0 ? n : end + 3;
            continue;
        }
        const auto gt = html.indexOf(QLatin1Char('>'), lt);
        if (gt < 0) {
            addText(html.mid(lt));
            break;
        }
        QString tagText = html.mid(lt + 1, gt - lt - 1).trimmed();
        i = gt + 1;
        if (tagText.startsWith(QLatin1Char('!')) || tagText.startsWith(QLatin1Char('?')))
            continue;
        if (tagText.startsWith(QLatin1Char('/'))) {
            close(tagText.mid(1).trimmed().toLower());
            continue;
        }
        bool selfClosing = tagText.endsWith(QLatin1Char('/'));
        if (selfClosing)
            tagText.chop(1);
        qsizetype nameEnd = 0;
        while (nameEnd < tagText.size() && !tagText.at(nameEnd).isSpace())
            ++nameEnd;
        auto node = std::make_unique<Node>();
        node->tag = tagText.left(nameEnd).toLower();
        // attributes: name="value" | name='value' | name=value | name
        qsizetype p = nameEnd;
        while (p < tagText.size()) {
            while (p < tagText.size() && tagText.at(p).isSpace())
                ++p;
            qsizetype ns = p;
            while (p < tagText.size() && !tagText.at(p).isSpace() && tagText.at(p) != QLatin1Char('='))
                ++p;
            const auto name = tagText.mid(ns, p - ns).toLower();
            QString value;
            if (p < tagText.size() && tagText.at(p) == QLatin1Char('=')) {
                ++p;
                if (p < tagText.size() && (tagText.at(p) == QLatin1Char('"') || tagText.at(p) == QLatin1Char('\''))) {
                    const QChar q = tagText.at(p);
                    const auto end = tagText.indexOf(q, p + 1);
                    value = tagText.mid(p + 1, (end < 0 ? tagText.size() : end) - p - 1);
                    p = end < 0 ? tagText.size() : end + 1;
                } else {
                    qsizetype vs = p;
                    while (p < tagText.size() && !tagText.at(p).isSpace())
                        ++p;
                    value = tagText.mid(vs, p - vs);
                }
            }
            if (!name.isEmpty())
                node->attrs.insert(name, decodeEntities(value));
        }
        // implicit ends: a block closes an open <p>; <li> closes the previous <li>, cells close cells
        if (blockTags().contains(node->tag) || node->tag == QStringLiteral("li"))
            close(QStringLiteral("p"));
        if (node->tag == QStringLiteral("li") && cur->tag == QStringLiteral("li"))
            cur = cur->parent;
        if ((node->tag == QStringLiteral("td") || node->tag == QStringLiteral("th"))
            && (cur->tag == QStringLiteral("td") || cur->tag == QStringLiteral("th")))
            cur = cur->parent;
        if (node->tag == QStringLiteral("tr")) {
            if (cur->tag == QStringLiteral("td") || cur->tag == QStringLiteral("th"))
                cur = cur->parent;
            if (cur->tag == QStringLiteral("tr"))
                cur = cur->parent;
        }
        node->parent = cur;
        Node *raw = node.get();
        const QString tag = node->tag;
        cur->children.push_back(std::move(node));
        if (tag == QStringLiteral("script") || tag == QStringLiteral("style")) {
            // skip their content entirely
            const auto end = html.indexOf(QStringLiteral("</") + tag, i, Qt::CaseInsensitive);
            const auto endGt = end < 0 ? -1 : html.indexOf(QLatin1Char('>'), end);
            i = endGt < 0 ? n : endGt + 1;
            continue;
        }
        if (!selfClosing && !voidTags().contains(tag))
            cur = raw;
    }
    return root;
}

QString escape(const QString &s)
{
    return s.toHtmlEscaped();
}

QString absolute(const QString &url, const QString &baseUrl)
{
    if (url.isEmpty() || baseUrl.isEmpty())
        return url;
    return QUrl(baseUrl + QLatin1Char('/')).resolved(QUrl(url)).toString();
}

class Builder
{
public:
    explicit Builder(QString baseUrl)
        : m_base(std::move(baseUrl))
    {
    }

    QVariantList blocks;

    void walkBlock(const Node *n)
    {
        for (const auto &child : n->children)
            block(child.get());
        flush();
    }

private:
    QString m_base;
    QString m_inline; // pending inline html of an implicit paragraph

    void flush()
    {
        const auto t = m_inline.trimmed();
        if (!t.isEmpty() && !isOnlyBreaks(t))
            blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("paragraph")}, {QStringLiteral("html"), t}});
        m_inline.clear();
    }

    static bool isOnlyBreaks(const QString &t)
    {
        QString s = t;
        s.remove(QStringLiteral("<br/>"));
        return s.trimmed().isEmpty();
    }

    void block(const Node *n)
    {
        const auto &tag = n->tag;
        if (tag.isEmpty() || !(blockTags().contains(tag) || tag == QStringLiteral("img") || tag == QStringLiteral("li"))) {
            m_inline += inlineHtml(n);
            return;
        }
        flush();
        if (tag == QStringLiteral("p") || tag == QStringLiteral("div") || tag == QStringLiteral("section")
            || tag == QStringLiteral("article") || tag == QStringLiteral("header") || tag == QStringLiteral("footer")
            || tag == QStringLiteral("aside")) {
            // a div may hold blocks itself
            bool hasBlocks = false;
            for (const auto &c : n->children)
                hasBlocks |= blockTags().contains(c->tag) || c->tag == QStringLiteral("img");
            if (hasBlocks) {
                walkBlock(n);
            } else {
                m_inline = childrenInline(n);
                flush();
            }
        } else if (tag.size() == 2 && tag.at(0) == QLatin1Char('h') && tag.at(1).isDigit()) {
            const auto html = childrenInline(n).trimmed();
            if (!html.isEmpty())
                blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("heading")},
                                          {QStringLiteral("level"), tag.at(1).digitValue()},
                                          {QStringLiteral("html"), html}});
        } else if (tag == QStringLiteral("ul") || tag == QStringLiteral("ol")) {
            QVariantList items;
            listItems(n, 0, &items);
            if (!items.isEmpty())
                blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("list")},
                                          {QStringLiteral("ordered"), tag == QStringLiteral("ol")},
                                          {QStringLiteral("items"), items}});
        } else if (tag == QStringLiteral("li")) {
            QVariantList items;
            items.append(QVariantMap{{QStringLiteral("html"), childrenInline(n).trimmed()}, {QStringLiteral("depth"), 0}});
            blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("list")}, {QStringLiteral("ordered"), false},
                                      {QStringLiteral("items"), items}});
        } else if (tag == QStringLiteral("blockquote")) {
            const auto html = blockAsInline(n).trimmed();
            if (!html.isEmpty())
                blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("quote")}, {QStringLiteral("html"), html}});
        } else if (tag == QStringLiteral("pre")) {
            blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("pre")}, {QStringLiteral("text"), rawText(n)}});
        } else if (tag == QStringLiteral("table")) {
            QVariantList rows;
            tableRows(n, &rows);
            if (!rows.isEmpty())
                blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("table")}, {QStringLiteral("rows"), rows}});
        } else if (tag == QStringLiteral("figure")) {
            QString caption;
            const Node *img = nullptr;
            findFigure(n, &img, &caption);
            if (img)
                image(img, caption);
            else
                walkBlock(n);
        } else if (tag == QStringLiteral("img")) {
            image(n, QString());
        } else if (tag == QStringLiteral("hr")) {
            blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("hr")}});
        }
    }

    void image(const Node *img, const QString &caption)
    {
        const auto src = img->attrs.value(QStringLiteral("src"));
        if (src.isEmpty())
            return;
        blocks.append(QVariantMap{{QStringLiteral("type"), QStringLiteral("image")},
                                  {QStringLiteral("src"), absolute(src, m_base)},
                                  {QStringLiteral("alt"), img->attrs.value(QStringLiteral("alt"))},
                                  {QStringLiteral("caption"), caption}});
    }

    void findFigure(const Node *n, const Node **img, QString *caption)
    {
        for (const auto &c : n->children) {
            if (c->tag == QStringLiteral("img") && !*img)
                *img = c.get();
            else if (c->tag == QStringLiteral("figcaption"))
                *caption = childrenInline(c.get()).trimmed();
            else if (!c->tag.isEmpty())
                findFigure(c.get(), img, caption);
        }
    }

    void listItems(const Node *list, int depth, QVariantList *items)
    {
        for (const auto &c : list->children) {
            if (c->tag != QStringLiteral("li"))
                continue;
            QString html;
            for (const auto &part : c->children) {
                if (part->tag == QStringLiteral("ul") || part->tag == QStringLiteral("ol"))
                    continue;
                html += part->tag == QStringLiteral("p") ? childrenInline(part.get()) : inlineHtml(part.get());
            }
            items->append(QVariantMap{{QStringLiteral("html"), html.trimmed()}, {QStringLiteral("depth"), depth}});
            for (const auto &part : c->children) {
                if (part->tag == QStringLiteral("ul") || part->tag == QStringLiteral("ol"))
                    listItems(part.get(), depth + 1, items);
            }
        }
    }

    void tableRows(const Node *n, QVariantList *rows)
    {
        for (const auto &c : n->children) {
            if (c->tag == QStringLiteral("tr")) {
                QVariantList cells;
                for (const auto &cell : c->children) {
                    if (cell->tag == QStringLiteral("td") || cell->tag == QStringLiteral("th"))
                        cells.append(QVariantMap{{QStringLiteral("html"), blockAsInline(cell.get()).trimmed()},
                                                 {QStringLiteral("header"), cell->tag == QStringLiteral("th")}});
                }
                if (!cells.isEmpty())
                    rows->append(QVariant(cells));
            } else if (!c->tag.isEmpty()) {
                tableRows(c.get(), rows); // thead, tbody, tfoot
            }
        }
    }

    // A block's content as inline html, paragraphs separated by line breaks (quotes, table cells).
    QString blockAsInline(const Node *n)
    {
        QString out;
        for (const auto &c : n->children) {
            if (c->tag == QStringLiteral("p") || c->tag == QStringLiteral("div")) {
                if (!out.trimmed().isEmpty())
                    out += QStringLiteral("<br/>");
                out += childrenInline(c.get());
            } else {
                out += inlineHtml(c.get());
            }
        }
        return out;
    }

    QString childrenInline(const Node *n)
    {
        QString out;
        for (const auto &c : n->children)
            out += inlineHtml(c.get());
        return out;
    }

    QString inlineHtml(const Node *n)
    {
        if (n->tag.isEmpty()) {
            QString t = n->text;
            t.replace(QLatin1Char('\n'), QLatin1Char(' '));
            t.replace(QLatin1Char('\t'), QLatin1Char(' '));
            while (t.contains(QStringLiteral("  ")))
                t.replace(QStringLiteral("  "), QStringLiteral(" "));
            return escape(t);
        }
        const auto &tag = n->tag;
        const auto inner = childrenInline(n);
        if (tag == QStringLiteral("b") || tag == QStringLiteral("strong"))
            return QStringLiteral("<b>") + inner + QStringLiteral("</b>");
        if (tag == QStringLiteral("i") || tag == QStringLiteral("em"))
            return QStringLiteral("<i>") + inner + QStringLiteral("</i>");
        if (tag == QStringLiteral("u"))
            return QStringLiteral("<u>") + inner + QStringLiteral("</u>");
        if (tag == QStringLiteral("s") || tag == QStringLiteral("strike") || tag == QStringLiteral("del"))
            return QStringLiteral("<s>") + inner + QStringLiteral("</s>");
        if (tag == QStringLiteral("code") || tag == QStringLiteral("kbd") || tag == QStringLiteral("tt"))
            return QStringLiteral("<code>") + inner + QStringLiteral("</code>");
        if (tag == QStringLiteral("br"))
            return QStringLiteral("<br/>");
        if (tag == QStringLiteral("a")) {
            const auto href = n->attrs.value(QStringLiteral("href"));
            const auto scheme = QUrl(href).scheme().toLower();
            // javascript: and data: links are dropped, the text stays
            if (href.isEmpty() || (!scheme.isEmpty() && scheme != QStringLiteral("http") && scheme != QStringLiteral("https")
                                   && scheme != QStringLiteral("mailto") && scheme != QStringLiteral("tel")))
                return inner;
            return QStringLiteral("<a href=\"") + escape(absolute(href, m_base)) + QStringLiteral("\">") + inner + QStringLiteral("</a>");
        }
        if (tag == QStringLiteral("img")) {
            const auto alt = n->attrs.value(QStringLiteral("alt"));
            return alt.isEmpty() ? QString() : escape(alt);
        }
        // unknown or block tags inside inline content: their text
        return inner;
    }

    static QString rawText(const Node *n)
    {
        if (n->tag.isEmpty())
            return n->text;
        if (n->tag == QStringLiteral("br"))
            return QStringLiteral("\n");
        QString out;
        for (const auto &c : n->children)
            out += rawText(c.get());
        return out;
    }
};

} // namespace

QVariantList toBlocks(const QString &html, const QString &baseUrl)
{
    const auto root = parse(html);
    Builder b(baseUrl);
    b.walkBlock(root.get());
    return b.blocks;
}

QString plainText(const QString &html)
{
    QString out;
    const auto root = parse(html);
    std::function<void(const Node *)> walk = [&](const Node *n) {
        if (n->tag.isEmpty()) {
            out += n->text;
            return;
        }
        if (blockTags().contains(n->tag) || n->tag == QStringLiteral("br") || n->tag == QStringLiteral("li"))
            out += QLatin1Char(' ');
        for (const auto &c : n->children)
            walk(c.get());
    };
    walk(root.get());
    return out.simplified();
}

} // namespace Exp::RichText
