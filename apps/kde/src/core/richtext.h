// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QString>
#include <QVariantList>

namespace Exp::RichText {

/**
 * docs/spec.md section 10: the html of a RichText field as a list of native blocks for QML (no web view).
 * Each block is a map with "type":
 *  paragraph {html}            heading {level 1..6, html}      quote {html}
 *  list {ordered, items:[{html, depth}]}                         pre {text}
 *  table {rows:[[{html, header}]]}                               image {src, alt, caption}
 *  hr {}
 * "html" is inline markup for Text.RichText with only b, i, u, s, code, a href and br; everything else is reduced to
 * its text. Relative links and images are made absolute against baseUrl.
 */
QVariantList toBlocks(const QString &html, const QString &baseUrl = QString());

/** The plain text of an html fragment (entities decoded, tags removed, whitespace collapsed). */
QString plainText(const QString &html);

} // namespace Exp::RichText
