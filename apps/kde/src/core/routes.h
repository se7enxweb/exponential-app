// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QString>
#include <QUrl>
#include <QVariantMap>

namespace Exp {

/**
 * The routes of docs/spec.md section 3.3, as deep links {urlScheme}:/<route> or plain paths.
 * screen: home, site, browse, content, location, path, search, saved, drafts, create, edit, versions, admin,
 * approvals, notifications, users, cache, system, settings, about, oauth; "" when the link is not understood.
 */
struct Route {
    QString screen;
    QVariantMap params;

    bool isValid() const { return !screen.isEmpty(); }
    QVariantMap toVariant() const;
    static Route parse(const QUrl &url, const QString &scheme = QString());
    static Route parse(const QString &pathOrUrl, const QString &scheme = QString());
    /** The path of a route ("/browse/12"), for the window history and "Copy link". */
    QString toPath() const;
};

} // namespace Exp
