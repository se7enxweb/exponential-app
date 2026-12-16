// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QTextCursor>

class QTextDocument;

namespace Exp {

/**
 * The rich text editor of spec 9 (ezxmltext): a native TextArea whose document is edited with paragraphs, H2–H4,
 * bold, italic, links, bulleted and numbered lists and quotes, and written back as the simple HTML subset the
 * kernel's input parser reads (FieldInput format HTML). Pasted HTML keeps only that subset.
 */
class RichTextBridge : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QQuickTextDocument *textDocument READ textDocument WRITE setTextDocument NOTIFY documentChanged)
    Q_PROPERTY(int cursorPosition MEMBER m_cursor NOTIFY selectionChanged)
    Q_PROPERTY(int selectionStart MEMBER m_selStart NOTIFY selectionChanged)
    Q_PROPERTY(int selectionEnd MEMBER m_selEnd NOTIFY selectionChanged)
    Q_PROPERTY(bool bold READ bold NOTIFY formatChanged)
    Q_PROPERTY(bool italic READ italic NOTIFY formatChanged)
    Q_PROPERTY(int headingLevel READ headingLevel NOTIFY formatChanged)
    Q_PROPERTY(QString listStyle READ listStyle NOTIFY formatChanged) // "", bullet, number
    Q_PROPERTY(bool quote READ quote NOTIFY formatChanged)
    Q_PROPERTY(QString link READ link NOTIFY formatChanged)

public:
    explicit RichTextBridge(QObject *parent = nullptr);

    QQuickTextDocument *textDocument() const { return m_quickDoc; }
    void setTextDocument(QQuickTextDocument *d);

    bool bold() const;
    bool italic() const;
    int headingLevel() const;
    QString listStyle() const;
    bool quote() const;
    QString link() const;

    Q_INVOKABLE void load(const QString &html);
    Q_INVOKABLE QString html() const;
    Q_INVOKABLE void toggleBold();
    Q_INVOKABLE void toggleItalic();
    Q_INVOKABLE void setHeading(int level); // 0 = paragraph
    Q_INVOKABLE void toggleList(const QString &style);
    Q_INVOKABLE void toggleQuote();
    Q_INVOKABLE void setLink(const QString &url);
    Q_INVOKABLE void updateFormat() { Q_EMIT formatChanged(); }

    /** The document as the simple HTML subset (also used by the tests). */
    static QString toSimpleHtml(const QTextDocument *doc);

Q_SIGNALS:
    void documentChanged();
    void selectionChanged();
    void formatChanged();
    void contentChanged();

private:
    QTextDocument *doc() const;
    QTextCursor cursor() const;
    void mergeFormat(const QTextCharFormat &f);

    QPointer<QQuickTextDocument> m_quickDoc;
    int m_cursor = 0, m_selStart = 0, m_selEnd = 0;
};

} // namespace Exp
