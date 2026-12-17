// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "capabilities.h"
#include "apiclient.h"
#include "authmanager.h"
#include "sitemanager.h"
#include "core/appconfig.h"

#include "expapp-version.h"

#include <QJsonArray>
#include <QPointer>
#include <QSet>
#include <QSysInfo>

namespace Exp {

static const QStringList s_adminSets = {QStringLiteral("health"), QStringLiteral("notifications"), QStringLiteral("cache"),
                                        QStringLiteral("editorial"), QStringLiteral("users"), QStringLiteral("analytics")};

Capabilities::Capabilities(SiteManager *sites, AuthManager *auth, ApiClient *api, const AppConfig &config, QObject *parent)
    : QObject(parent)
    , m_sites(sites)
    , m_auth(auth)
    , m_api(api)
    , m_modeReader(config.readerMode)
    , m_modeEditor(config.editorMode)
    , m_modeAdmin(config.adminMode)
{
    m_timer.setInterval(30 * 60 * 1000);
    connect(&m_timer, &QTimer::timeout, this, &Capabilities::refresh);
    m_timer.start();
    connect(m_sites, &SiteManager::currentSiteChanged, this, [this] {
        reset();
        refresh();
    });
    connect(m_auth, &AuthManager::signedInTo, this, [this](const QString &id) {
        if (id == m_sites->currentSiteId())
            refresh();
    });
    connect(m_auth, &AuthManager::signedOutOf, this, [this](const QString &id) {
        if (id == m_sites->currentSiteId())
            refresh();
    });
    refresh();
}

void Capabilities::reset()
{
    m_ready = false;
    m_version.clear();
    m_sets.clear();
    m_operations.clear();
    m_graphql = false;
    m_user.clear();
    m_siteaccess.clear();
    m_translations.clear();
    m_access.clear();
    m_editorial.clear();
    Q_EMIT changed();
}

void Capabilities::refresh()
{
    const auto siteId = m_sites->currentSiteId();
    if (siteId.isEmpty())
        return;
    const int gen = ++m_generation;
    m_pending = 3;
    Q_EMIT changed();
    QPointer<Capabilities> self(this);

    ContentCall v;
    v.op = ContentOp::Version;
    m_api->content(siteId, v, [self, gen](const Response &r) {
        if (!self || gen != self->m_generation)
            return;
        if (!r.error.isError())
            self->m_version = r.json().toVariantMap();
        self->done();
    });

    m_api->operation(siteId, "GET", QStringLiteral("/operations"), {}, {}, [self, gen, siteId](const Response &r) {
        if (!self || gen != self->m_generation)
            return;
        QStringList sets, ops;
        if (!r.error.isError()) {
            const auto o = r.json();
            for (const auto &s : o.value(QStringLiteral("sets")).toArray())
                sets.append(s.toObject().value(QStringLiteral("set")).toString());
            for (const auto &op : o.value(QStringLiteral("operations")).toArray())
                ops.append(op.toObject().value(QStringLiteral("id")).toString());
        }
        self->m_sets = sets;
        self->m_operations = ops;
        if (sets.contains(QStringLiteral("editorial")) && self->m_auth->hasSession(siteId)) {
            ++self->m_pending;
            self->m_api->operation(siteId, "GET", QStringLiteral("/editorial/capabilities"), {}, {}, [self, gen](const Response &r) {
                if (!self || gen != self->m_generation)
                    return;
                self->m_editorial = r.error.isError() ? QVariantMap() : r.json().toVariantMap();
                self->done();
            });
        }
        // access.check decides the modes when the set is on (spec 2)
        if (sets.contains(QStringLiteral("access")) && self->m_auth->hasSession(siteId)) {
            ++self->m_pending;
            QUrlQuery q;
            q.addQueryItem(QStringLiteral("functions"),
                           QStringLiteral("content/create,content/edit,setup/managecache,setup/system_info,user/read"));
            self->m_api->operation(siteId, "GET", QStringLiteral("/access/check"), q, {}, [self, gen](const Response &r) {
                if (!self || gen != self->m_generation)
                    return;
                QVariantMap access;
                if (!r.error.isError()) {
                    const auto o = r.json();
                    // {"items": [{"module": "content", "function": "create", "access": "yes|limited|no"}, ...]}
                    for (const auto &e : o.value(QStringLiteral("items")).toArray()) {
                        const auto eo = e.toObject();
                        const auto module = eo.value(QStringLiteral("module")).toString();
                        const auto function = eo.value(QStringLiteral("function")).toString();
                        access.insert(module.isEmpty() ? function : QString(module + QLatin1Char('/') + function),
                                      eo.value(QStringLiteral("access")).toString());
                    }
                }
                self->m_access = access;
                self->done();
            });
        }
        self->done();
    });

    m_api->graphql(siteId, ApiClient::document(QStringLiteral("Session")), {}, [self, gen](const Response &r) {
        if (!self || gen != self->m_generation)
            return;
        const auto data = r.json().value(QStringLiteral("data")).toObject();
        self->m_graphql = r.status == 200 && !data.isEmpty();
        self->m_user = data.value(QStringLiteral("currentUser")).toObject().toVariantMap();
        self->m_siteaccess = data.value(QStringLiteral("siteaccess")).toObject().toVariantMap();
        self->m_translations = data.value(QStringLiteral("translations")).toArray().toVariantList();
        self->done();
    });
}

void Capabilities::done()
{
    if (m_pending > 0)
        --m_pending;
    if (m_pending == 0)
        m_ready = true;
    Q_EMIT changed();
}

int Capabilities::rootLocationId() const
{
    const int root = m_siteaccess.value(QStringLiteral("rootNodeId")).toInt();
    return root > 0 ? root : 2;
}

bool Capabilities::readerAvailable() const
{
    return m_modeReader;
}

bool Capabilities::editorAvailable() const
{
    if (!m_modeEditor || !m_auth->hasSession(m_sites->currentSiteId()))
        return false;
    if (!m_access.isEmpty()) {
        for (const auto &f : {QStringLiteral("content/create"), QStringLiteral("content/edit")}) {
            const auto a = m_access.value(f).toString();
            if (a == QStringLiteral("yes") || a == QStringLiteral("limited"))
                return true;
        }
        return false;
    }
    return m_graphql && !m_user.isEmpty() && !m_user.value(QStringLiteral("anonymous")).toBool();
}

bool Capabilities::adminAvailable() const
{
    if (!m_modeAdmin || !m_auth->hasSession(m_sites->currentSiteId()))
        return false;
    if (!m_access.isEmpty()) {
        for (const auto &f : {QStringLiteral("setup/managecache"), QStringLiteral("setup/system_info"), QStringLiteral("user/read")}) {
            const auto a = m_access.value(f).toString();
            if (a == QStringLiteral("yes") || a == QStringLiteral("limited"))
                return true;
        }
        return false;
    }
    for (const auto &s : s_adminSets) {
        if (m_sets.contains(s))
            return true;
    }
    return false;
}

QString Capabilities::diagnosticSummary() const
{
    QStringList lines;
    lines << QStringLiteral("App: Exponential for KDE %1 (Qt %2, %3)").arg(QStringLiteral(EXPAPP_VERSION_STRING), QString::fromLatin1(qVersion()),
                                                                          QSysInfo::prettyProductName());
    const auto *s = m_sites->current();
    if (s)
        lines << QStringLiteral("Site: %1").arg(QUrl(s->baseUrl).host());
    lines << QStringLiteral("Kernel: %1").arg(m_version.value(QStringLiteral("kernel")).toString());
    lines << QStringLiteral("API: %1, schema %2").arg(m_version.value(QStringLiteral("api")).toString(),
                                                      m_version.value(QStringLiteral("schemaHash")).toString());
    const auto sa = m_siteaccess.value(QStringLiteral("name")).toString();
    lines << QStringLiteral("Siteaccess: %1").arg(sa.isEmpty() ? m_version.value(QStringLiteral("siteaccess")).toString() : sa);
    lines << QStringLiteral("Languages: %1").arg(m_siteaccess.value(QStringLiteral("languages")).toStringList().join(QStringLiteral(", ")));
    lines << QStringLiteral("GraphQL: %1").arg(m_graphql ? QStringLiteral("on") : QStringLiteral("off"));
    lines << QStringLiteral("Feature sets: %1").arg(m_sets.isEmpty() ? QStringLiteral("none") : m_sets.join(QStringLiteral(", ")));
    lines << QStringLiteral("Signed in: %1").arg(m_auth->hasSession(m_sites->currentSiteId()) ? QStringLiteral("yes") : QStringLiteral("no"));
    return lines.join(QLatin1Char('\n'));
}

} // namespace Exp
