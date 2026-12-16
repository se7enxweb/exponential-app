// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "routes.h"

#include <QUrlQuery>

namespace Exp {

namespace {

bool positiveInt(const QString &s, int *out)
{
    bool ok = false;
    const int v = s.toInt(&ok);
    if (!ok || v <= 0)
        return false;
    *out = v;
    return true;
}

} // namespace

QVariantMap Route::toVariant() const
{
    QVariantMap m = params;
    m.insert(QStringLiteral("screen"), screen);
    return m;
}

Route Route::parse(const QString &pathOrUrl, const QString &scheme)
{
    if (pathOrUrl.startsWith(QLatin1Char('/')))
        return parse(QUrl(QStringLiteral("x-route:") + pathOrUrl), QStringLiteral("x-route"));
    return parse(QUrl(pathOrUrl), scheme);
}

Route Route::parse(const QUrl &url, const QString &scheme)
{
    Route r;
    if (!scheme.isEmpty() && url.scheme() != scheme)
        return r;
    // {scheme}:/browse/12 and {scheme}://browse/12 both work (some launchers add the authority form).
    QString path = url.path(QUrl::FullyDecoded);
    if (!url.host().isEmpty())
        path.prepend(QLatin1Char('/') + url.host());
    const QStringList parts = path.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    const QUrlQuery query(url);
    int id = 0;

    if (parts.isEmpty()) {
        r.screen = QStringLiteral("home");
        return r;
    }
    const QString head = parts.first();
    if (head == QStringLiteral("s") && parts.size() == 2) {
        r.screen = QStringLiteral("site");
        r.params.insert(QStringLiteral("siteId"), parts.at(1));
    } else if ((head == QStringLiteral("browse") || head == QStringLiteral("location") || head == QStringLiteral("content"))
               && parts.size() == 2 && positiveInt(parts.at(1), &id)) {
        r.screen = head;
        r.params.insert(head == QStringLiteral("content") ? QStringLiteral("contentId") : QStringLiteral("locationId"), id);
    } else if (head == QStringLiteral("browse") && parts.size() == 1) {
        r.screen = QStringLiteral("browse"); // the site's root location
    } else if (head == QStringLiteral("signin") && parts.size() == 1) {
        r.screen = QStringLiteral("signin");
    } else if (head == QStringLiteral("path") && parts.size() >= 2) {
        r.screen = QStringLiteral("path");
        r.params.insert(QStringLiteral("path"), QString(QLatin1Char('/') + parts.mid(1).join(QLatin1Char('/'))));
    } else if (head == QStringLiteral("search") && parts.size() == 1) {
        r.screen = QStringLiteral("search");
        r.params.insert(QStringLiteral("q"), query.queryItemValue(QStringLiteral("q"), QUrl::FullyDecoded));
        const auto classes = query.queryItemValue(QStringLiteral("classes"), QUrl::FullyDecoded);
        r.params.insert(QStringLiteral("classes"), classes.isEmpty() ? QStringList() : classes.split(QLatin1Char(',')));
    } else if (head == QStringLiteral("saved") && parts.size() == 1) {
        r.screen = QStringLiteral("saved");
    } else if (head == QStringLiteral("edit") && parts.size() >= 2) {
        if (parts.at(1) == QStringLiteral("drafts") && parts.size() == 2) {
            r.screen = QStringLiteral("drafts");
        } else if (parts.at(1) == QStringLiteral("media") && parts.size() == 2) {
            r.screen = QStringLiteral("media");
        } else if (parts.at(1) == QStringLiteral("new") && parts.size() == 2) {
            r.screen = QStringLiteral("create");
            int parent = 0;
            if (positiveInt(query.queryItemValue(QStringLiteral("parent")), &parent))
                r.params.insert(QStringLiteral("parentLocationId"), parent);
            const auto cls = query.queryItemValue(QStringLiteral("class"));
            if (!cls.isEmpty())
                r.params.insert(QStringLiteral("classIdentifier"), cls);
        } else if (positiveInt(parts.at(1), &id) && parts.size() == 3) {
            int version = 0;
            r.params.insert(QStringLiteral("contentId"), id);
            if (parts.at(2) == QStringLiteral("versions")) {
                r.screen = QStringLiteral("versions");
            } else if (parts.at(2) == QStringLiteral("current") || parts.at(2) == QStringLiteral("locations")
                       || parts.at(2) == QStringLiteral("translations")) {
                // current: a new draft from the published version; locations, translations: E5/E6 (L for Linux)
                r.screen = parts.at(2) == QStringLiteral("current") ? QStringLiteral("edit") : parts.at(2);
                r.params.insert(QStringLiteral("version"), 0);
                const auto lang = query.queryItemValue(QStringLiteral("language"));
                if (!lang.isEmpty())
                    r.params.insert(QStringLiteral("language"), lang);
            } else if (positiveInt(parts.at(2), &version)) {
                r.screen = QStringLiteral("edit");
                r.params.insert(QStringLiteral("version"), version);
                const auto lang = query.queryItemValue(QStringLiteral("language"));
                if (!lang.isEmpty())
                    r.params.insert(QStringLiteral("language"), lang);
            } else {
                r.params.clear();
            }
        }
    } else if (head == QStringLiteral("admin")) {
        if (parts.size() == 1)
            r.screen = QStringLiteral("admin");
        else if (parts.size() == 2) {
            static const QStringList admin = {QStringLiteral("approvals"), QStringLiteral("notifications"), QStringLiteral("users"),
                                              QStringLiteral("cache"), QStringLiteral("system")};
            if (admin.contains(parts.at(1)))
                r.screen = parts.at(1);
        }
    } else if ((head == QStringLiteral("settings") || head == QStringLiteral("about")) && parts.size() == 1) {
        r.screen = head;
    } else if (head == QStringLiteral("oauth") && parts.size() == 2 && parts.at(1) == QStringLiteral("callback")) {
        r.screen = QStringLiteral("oauth");
    }
    return r;
}

QString Route::toPath() const
{
    const auto p = [this](const char *k) { return params.value(QLatin1String(k)).toString(); };
    if (screen == QStringLiteral("home"))
        return QStringLiteral("/");
    if (screen == QStringLiteral("site"))
        return QStringLiteral("/s/") + p("siteId");
    if (screen == QStringLiteral("browse") && !params.contains(QStringLiteral("locationId")))
        return QStringLiteral("/browse");
    if (screen == QStringLiteral("signin"))
        return QStringLiteral("/signin");
    if (screen == QStringLiteral("media"))
        return QStringLiteral("/edit/media");
    if (screen == QStringLiteral("browse") || screen == QStringLiteral("location"))
        return QLatin1Char('/') + screen + QLatin1Char('/') + p("locationId");
    if (screen == QStringLiteral("content"))
        return QStringLiteral("/content/") + p("contentId");
    if (screen == QStringLiteral("path"))
        return QStringLiteral("/path") + p("path");
    if (screen == QStringLiteral("search")) {
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("q"), p("q"));
        const auto classes = params.value(QStringLiteral("classes")).toStringList();
        if (!classes.isEmpty())
            q.addQueryItem(QStringLiteral("classes"), classes.join(QLatin1Char(',')));
        return QStringLiteral("/search?") + q.toString(QUrl::FullyEncoded);
    }
    if (screen == QStringLiteral("saved") || screen == QStringLiteral("settings") || screen == QStringLiteral("admin")
        || screen == QStringLiteral("about"))
        return QLatin1Char('/') + screen;
    if (screen == QStringLiteral("drafts"))
        return QStringLiteral("/edit/drafts");
    if (screen == QStringLiteral("versions"))
        return QStringLiteral("/edit/") + p("contentId") + QStringLiteral("/versions");
    if (screen == QStringLiteral("edit"))
        return QStringLiteral("/edit/") + p("contentId") + QLatin1Char('/')
            + (params.value(QStringLiteral("version")).toInt() > 0 ? p("version") : QStringLiteral("current"));
    if (screen == QStringLiteral("locations") || screen == QStringLiteral("translations"))
        return QStringLiteral("/edit/") + p("contentId") + QLatin1Char('/') + screen;
    if (screen == QStringLiteral("create"))
        return QStringLiteral("/edit/new");
    if (screen == QStringLiteral("oauth"))
        return QStringLiteral("/oauth/callback");
    return QStringLiteral("/admin/") + screen;
}

} // namespace Exp
