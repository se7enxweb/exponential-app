// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "richtextbridge.h"

#include <QTextBlock>
#include <QTextDocument>
#include <QTextList>

namespace Exp {

namespace {

constexpr int QuoteMargin = 32;

bool isQuote(const QTextBlockFormat &f)
{
    return f.property(QTextFormat::BlockQuoteLevel).toInt() > 0 || (f.leftMargin() >= 20 && f.headingLevel() == 0);
}

QString escape(const QString &s)
{
    QString out = s.toHtmlEscaped();
    out.replace(QChar::LineSeparator, QStringLiteral("<br/>"));
    out.replace(QChar(0x2029), QStringLiteral("<br/>"));
    return out;
}

QString inlineHtml(const QTextBlock &block)
{
    QString out;
    for (auto it = block.begin(); !it.atEnd(); ++it) {
        const auto frag = it.fragment();
        if (!frag.isValid())
            continue;
        const auto f = frag.charFormat();
        QString text = escape(frag.text());
        if (text.isEmpty())
            continue;
        // the heading's own weight is not bold text
        if (f.fontWeight() >= QFont::DemiBold && block.blockFormat().headingLevel() == 0)
            text = QStringLiteral("<b>") + text + QStringLiteral("</b>");
        if (f.fontItalic() && !isQuote(block.blockFormat()))
            text = QStringLiteral("<i>") + text + QStringLiteral("</i>");
        if (f.isAnchor() && !f.anchorHref().isEmpty())
            text = QStringLiteral("<a href=\"") + f.anchorHref().toHtmlEscaped() + QStringLiteral("\">") + text + QStringLiteral("</a>");
        out += text;
    }
    // merge adjacent identical tags (<b>a</b><b>b</b> -> <b>ab</b>)
    for (const auto tag : {QStringLiteral("b"), QStringLiteral("i")})
        out.replace(QStringLiteral("</%1><%1>").arg(tag), QString());
    return out;
}

} // namespace

RichTextBridge::RichTextBridge(QObject *parent)
    : QObject(parent)
{
    connect(this, &RichTextBridge::selectionChanged, this, &RichTextBridge::formatChanged);
}

void RichTextBridge::setTextDocument(QQuickTextDocument *d)
{
    if (d == m_quickDoc)
        return;
    m_quickDoc = d;
    if (auto *td = doc())
        connect(td, &QTextDocument::contentsChanged, this, &RichTextBridge::contentChanged);
    Q_EMIT documentChanged();
}

QTextDocument *RichTextBridge::doc() const
{
    return m_quickDoc ? m_quickDoc->textDocument() : nullptr;
}

QTextCursor RichTextBridge::cursor() const
{
    auto *d = doc();
    if (!d)
        return {};
    QTextCursor c(d);
    if (m_selStart != m_selEnd) {
        c.setPosition(m_selStart);
        c.setPosition(m_selEnd, QTextCursor::KeepAnchor);
    } else {
        c.setPosition(qBound(0, m_cursor, d->characterCount() - 1));
    }
    return c;
}

bool RichTextBridge::bold() const
{
    return cursor().charFormat().fontWeight() >= QFont::DemiBold && headingLevel() == 0;
}

bool RichTextBridge::italic() const
{
    return cursor().charFormat().fontItalic();
}

int RichTextBridge::headingLevel() const
{
    return cursor().blockFormat().headingLevel();
}

QString RichTextBridge::listStyle() const
{
    const auto *list = cursor().currentList();
    if (!list)
        return {};
    return list->format().style() == QTextListFormat::ListDecimal ? QStringLiteral("number") : QStringLiteral("bullet");
}

bool RichTextBridge::quote() const
{
    return !cursor().currentList() && isQuote(cursor().blockFormat());
}

QString RichTextBridge::link() const
{
    return cursor().charFormat().anchorHref();
}

void RichTextBridge::load(const QString &html)
{
    if (auto *d = doc()) {
        d->setHtml(html.isEmpty() ? QStringLiteral("<p></p>") : html);
        Q_EMIT formatChanged();
    }
}

QString RichTextBridge::html() const
{
    return toSimpleHtml(doc());
}

void RichTextBridge::mergeFormat(const QTextCharFormat &f)
{
    auto c = cursor();
    if (c.isNull())
        return;
    if (!c.hasSelection())
        c.select(QTextCursor::WordUnderCursor);
    c.mergeCharFormat(f);
    Q_EMIT formatChanged();
}

void RichTextBridge::toggleBold()
{
    QTextCharFormat f;
    f.setFontWeight(bold() ? QFont::Normal : QFont::Bold);
    mergeFormat(f);
}

void RichTextBridge::toggleItalic()
{
    QTextCharFormat f;
    f.setFontItalic(!italic());
    mergeFormat(f);
}

void RichTextBridge::setHeading(int level)
{
    auto c = cursor();
    if (c.isNull())
        return;
    c.beginEditBlock();
    QTextBlockFormat bf;
    bf.setHeadingLevel(level);
    if (level > 0) {
        bf.setProperty(QTextFormat::BlockQuoteLevel, 0);
        bf.setLeftMargin(0);
    }
    c.mergeBlockFormat(bf);
    // headings carry their size; paragraphs the normal size
    QTextCharFormat cf;
    cf.setFontWeight(level > 0 ? QFont::Bold : QFont::Normal);
    cf.setProperty(QTextFormat::FontSizeAdjustment, level > 0 ? 4 - level : 0);
    c.select(QTextCursor::BlockUnderCursor);
    c.mergeCharFormat(cf);
    c.endEditBlock();
    Q_EMIT formatChanged();
}

void RichTextBridge::toggleList(const QString &style)
{
    auto c = cursor();
    if (c.isNull())
        return;
    c.beginEditBlock();
    if (auto *list = c.currentList()) {
        const bool same = (style == QStringLiteral("number")) == (list->format().style() == QTextListFormat::ListDecimal);
        if (same) {
            // leave the list
            for (int i = list->count() - 1; i >= 0; --i) {
                const auto block = list->item(i);
                if (block.position() <= c.selectionEnd() && block.position() + block.length() > c.selectionStart())
                    list->remove(block);
            }
            QTextBlockFormat bf = c.blockFormat();
            bf.setIndent(0);
            c.setBlockFormat(bf);
        } else {
            auto lf = list->format();
            lf.setStyle(style == QStringLiteral("number") ? QTextListFormat::ListDecimal : QTextListFormat::ListDisc);
            list->setFormat(lf);
        }
    } else {
        QTextListFormat lf;
        lf.setStyle(style == QStringLiteral("number") ? QTextListFormat::ListDecimal : QTextListFormat::ListDisc);
        c.createList(lf);
    }
    c.endEditBlock();
    Q_EMIT formatChanged();
}

void RichTextBridge::toggleQuote()
{
    auto c = cursor();
    if (c.isNull())
        return;
    const bool on = !quote();
    QTextBlockFormat bf;
    bf.setProperty(QTextFormat::BlockQuoteLevel, on ? 1 : 0);
    bf.setLeftMargin(on ? QuoteMargin : 0);
    bf.setHeadingLevel(0);
    c.mergeBlockFormat(bf);
    Q_EMIT formatChanged();
}

void RichTextBridge::setLink(const QString &url)
{
    QTextCharFormat f;
    const auto u = url.trimmed();
    f.setAnchor(!u.isEmpty());
    f.setAnchorHref(u);
    f.setFontUnderline(!u.isEmpty());
    mergeFormat(f);
}

QString RichTextBridge::toSimpleHtml(const QTextDocument *doc)
{
    if (!doc)
        return {};
    QString out;
    const QTextList *openList = nullptr;
    bool inQuote = false;
    auto closeList = [&] {
        if (openList) {
            out += openList->format().style() == QTextListFormat::ListDecimal ? QStringLiteral("</ol>") : QStringLiteral("</ul>");
            openList = nullptr;
        }
    };
    auto closeQuote = [&] {
        if (inQuote) {
            out += QStringLiteral("</blockquote>");
            inQuote = false;
        }
    };
    for (auto block = doc->begin(); block.isValid(); block = block.next()) {
        const auto inner = inlineHtml(block);
        const auto bf = block.blockFormat();
        if (const auto *list = block.textList()) {
            closeQuote();
            if (list != openList) {
                closeList();
                openList = list;
                out += list->format().style() == QTextListFormat::ListDecimal ? QStringLiteral("<ol>") : QStringLiteral("<ul>");
            }
            out += QStringLiteral("<li>") + inner + QStringLiteral("</li>");
            continue;
        }
        closeList();
        if (inner.trimmed().isEmpty())
            continue; // empty paragraphs are not content
        if (isQuote(bf)) {
            if (!inQuote) {
                out += QStringLiteral("<blockquote>");
                inQuote = true;
            }
            out += QStringLiteral("<p>") + inner + QStringLiteral("</p>");
            continue;
        }
        closeQuote();
        const int level = bf.headingLevel();
        if (level > 0) {
            const int h = qBound(2, level, 4); // H2–H4 (spec 9)
            out += QStringLiteral("<h%1>").arg(h) + inner + QStringLiteral("</h%1>").arg(h);
        } else {
            out += QStringLiteral("<p>") + inner + QStringLiteral("</p>");
        }
    }
    closeList();
    closeQuote();
    return out;
}

} // namespace Exp
