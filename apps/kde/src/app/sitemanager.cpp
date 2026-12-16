// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "sitemanager.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QUrl>

namespace Exp {

SiteManager::SiteManager(const AppConfig &config, QNetworkAccessManager *nam, QObject *parent)
    : QAbstractListModel(parent)
    , m_config(config)
    , m_nam(nam)
{
    load();
}

void SiteManager::load()
{
    m_sites = m_config.sites;
    if (m_config.allowUserSites) {
        const int n = m_settings.beginReadArray(QStringLiteral("Sites"));
        for (int i = 0; i < n; ++i) {
            m_settings.setArrayIndex(i);
            SiteEntry s;
            s.id = m_settings.value(QStringLiteral("id")).toString();
            s.name = m_settings.value(QStringLiteral("name")).toString();
            s.baseUrl = normalizeBaseUrl(m_settings.value(QStringLiteral("baseUrl")).toString(), m_allowHttp);
            s.siteaccess = m_settings.value(QStringLiteral("siteaccess")).toString();
            s.clientId = m_settings.value(QStringLiteral("clientId"), QStringLiteral("exponential-app")).toString();
            s.loopbackRedirect = m_settings.value(QStringLiteral("loopback")).toBool();
            if (s.id.isEmpty() || s.baseUrl.isEmpty() || site(s.id))
                continue;
            m_sites.append(s);
        }
        m_settings.endArray();
    }
    // Overrides the user made to configured sites (redirect kind, client id), and the order.
    for (auto &s : m_sites) {
        if (!s.fromConfig)
            continue;
        const auto prefix = QStringLiteral("SiteOverrides/%1/").arg(s.id);
        s.loopbackRedirect = m_settings.value(prefix + QStringLiteral("loopback"), s.loopbackRedirect).toBool();
        s.clientId = m_settings.value(prefix + QStringLiteral("clientId"), s.clientId).toString();
    }
    const auto order = m_settings.value(QStringLiteral("SiteOrder")).toStringList();
    if (!order.isEmpty()) {
        std::stable_sort(m_sites.begin(), m_sites.end(), [&](const SiteEntry &a, const SiteEntry &b) {
            const auto ia = order.indexOf(a.id), ib = order.indexOf(b.id);
            return (ia < 0 ? INT_MAX : ia) < (ib < 0 ? INT_MAX : ib);
        });
    }
    m_default = m_settings.value(QStringLiteral("DefaultSite"), m_config.defaultSite).toString();
    if (!site(m_default))
        m_default = m_sites.isEmpty() ? QString() : m_sites.first().id;
    m_current = m_settings.value(QStringLiteral("CurrentSite"), m_default).toString();
    if (!site(m_current))
        m_current = m_default;
}

void SiteManager::save()
{
    m_settings.beginWriteArray(QStringLiteral("Sites"));
    int i = 0;
    for (const auto &s : std::as_const(m_sites)) {
        if (s.fromConfig)
            continue;
        m_settings.setArrayIndex(i++);
        m_settings.setValue(QStringLiteral("id"), s.id);
        m_settings.setValue(QStringLiteral("name"), s.name);
        m_settings.setValue(QStringLiteral("baseUrl"), s.baseUrl);
        m_settings.setValue(QStringLiteral("siteaccess"), s.siteaccess);
        m_settings.setValue(QStringLiteral("clientId"), s.clientId);
        m_settings.setValue(QStringLiteral("loopback"), s.loopbackRedirect);
    }
    m_settings.endArray();
    for (const auto &s : std::as_const(m_sites)) {
        if (!s.fromConfig)
            continue;
        const auto prefix = QStringLiteral("SiteOverrides/%1/").arg(s.id);
        m_settings.setValue(prefix + QStringLiteral("loopback"), s.loopbackRedirect);
        m_settings.setValue(prefix + QStringLiteral("clientId"), s.clientId);
    }
    QStringList order;
    for (const auto &s : std::as_const(m_sites))
        order.append(s.id);
    m_settings.setValue(QStringLiteral("SiteOrder"), order);
    m_settings.setValue(QStringLiteral("DefaultSite"), m_default);
    m_settings.setValue(QStringLiteral("CurrentSite"), m_current);
}

int SiteManager::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_sites.size());
}

QVariant SiteManager::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_sites.size())
        return {};
    const auto &s = m_sites.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case NameRole: return s.name;
    case IdRole: return s.id;
    case BaseUrlRole: return s.baseUrl;
    case HostRole: return QUrl(s.baseUrl).host();
    case SiteaccessRole: return s.siteaccess;
    case ClientIdRole: return s.clientId;
    case FromConfigRole: return s.fromConfig;
    case LoopbackRole: return s.loopbackRedirect;
    case IsDefaultRole: return s.id == m_default;
    case IsCurrentRole: return s.id == m_current;
    }
    return {};
}

QHash<int, QByteArray> SiteManager::roleNames() const
{
    return {{IdRole, "siteId"},           {NameRole, "name"},         {BaseUrlRole, "baseUrl"},
            {HostRole, "host"},           {SiteaccessRole, "siteaccess"}, {ClientIdRole, "clientId"},
            {FromConfigRole, "fromConfig"}, {LoopbackRole, "loopback"}, {IsDefaultRole, "isDefault"},
            {IsCurrentRole, "isCurrent"}};
}

const SiteEntry *SiteManager::site(const QString &id) const
{
    for (const auto &s : m_sites) {
        if (s.id == id)
            return &s;
    }
    return nullptr;
}

QVariantMap SiteManager::toVariant(const SiteEntry &s)
{
    return {{QStringLiteral("id"), s.id},           {QStringLiteral("name"), s.name},
            {QStringLiteral("baseUrl"), s.baseUrl}, {QStringLiteral("host"), QUrl(s.baseUrl).host()},
            {QStringLiteral("siteaccess"), s.siteaccess}, {QStringLiteral("clientId"), s.clientId},
            {QStringLiteral("fromConfig"), s.fromConfig}, {QStringLiteral("loopback"), s.loopbackRedirect}};
}

QVariantMap SiteManager::currentSite() const
{
    const auto *s = current();
    return s ? toVariant(*s) : QVariantMap();
}

void SiteManager::setCurrentSiteId(const QString &id)
{
    if (id == m_current || !site(id))
        return;
    m_current = id;
    save();
    Q_EMIT dataChanged(index(0), index(rowCount() - 1), {IsCurrentRole});
    Q_EMIT currentSiteChanged();
}

void SiteManager::check(const QString &input)
{
    cancelCheck();
    const auto baseUrl = normalizeBaseUrl(input, m_allowHttp);
    if (baseUrl.isEmpty()) {
        finishCheck({{QStringLiteral("ok"), false}, {QStringLiteral("problem"), QStringLiteral("invalidUrl")}});
        return;
    }
    for (const auto &s : std::as_const(m_sites)) {
        if (s.baseUrl == baseUrl) {
            finishCheck({{QStringLiteral("ok"), false}, {QStringLiteral("problem"), QStringLiteral("duplicate")},
                         {QStringLiteral("id"), s.id}, {QStringLiteral("name"), s.name}});
            return;
        }
    }
    m_checking = true;
    Q_EMIT checkingChanged();
    QNetworkRequest req(QUrl(baseUrl + QStringLiteral("/api/content/v1/version")));
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(15000);
    m_checkReply = m_nam->get(req);
    auto *reply = m_checkReply.data();
    connect(reply, &QNetworkReply::finished, this, [this, reply, baseUrl] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto body = reply->readAll();
        const auto json = QJsonDocument::fromJson(body).object();
        QVariantMap r{{QStringLiteral("baseUrl"), baseUrl}, {QStringLiteral("ok"), false}};
        if (reply->error() == QNetworkReply::OperationCanceledError)
            return;
        if (status == 0) {
            r.insert(QStringLiteral("problem"), QStringLiteral("unreachable"));
            r.insert(QStringLiteral("detail"), reply->errorString());
        } else if (status == 404 && json.value(QStringLiteral("code")).toString().compare(QStringLiteral("DISABLED"), Qt::CaseInsensitive) == 0) {
            r.insert(QStringLiteral("problem"), QStringLiteral("disabled"));
        } else if (status == 404 && json.contains(QStringLiteral("status"))) {
            // an Exponential problem answer, but no /version: older than the content API 1
            r.insert(QStringLiteral("problem"), QStringLiteral("tooOld"));
        } else if (status != 200 || !json.contains(QStringLiteral("api"))) {
            r.insert(QStringLiteral("problem"), QStringLiteral("notExponential"));
        } else {
            r.insert(QStringLiteral("ok"), true);
            r.insert(QStringLiteral("kernel"), json.value(QStringLiteral("kernel")).toString());
            r.insert(QStringLiteral("api"), json.value(QStringLiteral("api")).toInt());
            r.insert(QStringLiteral("siteaccess"), json.value(QStringLiteral("siteaccess")).toString());
            r.insert(QStringLiteral("name"), QUrl(baseUrl).host());
            r.insert(QStringLiteral("id"), siteIdFromUrl(baseUrl));
            // The name of the root content, when the site lets anonymous users read it.
            QNetworkRequest root(QUrl(baseUrl + QStringLiteral("/api/content/v1/resolve?path=%2F")));
            root.setRawHeader("Accept", "application/json");
            root.setTransferTimeout(10000);
            auto *rootReply = m_nam->get(root);
            m_checkReply = rootReply;
            connect(rootReply, &QNetworkReply::finished, this, [this, rootReply, r]() mutable {
                rootReply->deleteLater();
                if (rootReply->error() == QNetworkReply::OperationCanceledError)
                    return;
                const auto o = QJsonDocument::fromJson(rootReply->readAll()).object();
                const auto name = o.value(QStringLiteral("name")).toString();
                if (!name.isEmpty())
                    r.insert(QStringLiteral("name"), name);
                finishCheck(r);
            });
            return;
        }
        finishCheck(r);
    });
}

void SiteManager::cancelCheck()
{
    if (m_checkReply)
        m_checkReply->abort();
    if (m_checking) {
        m_checking = false;
        Q_EMIT checkingChanged();
    }
}

void SiteManager::finishCheck(const QVariantMap &result)
{
    m_checking = false;
    Q_EMIT checkingChanged();
    Q_EMIT checked(result);
}

QString SiteManager::add(const QVariantMap &v)
{
    if (!m_config.allowUserSites)
        return {};
    SiteEntry s;
    s.baseUrl = normalizeBaseUrl(v.value(QStringLiteral("baseUrl")).toString(), m_allowHttp);
    if (s.baseUrl.isEmpty())
        return {};
    s.name = v.value(QStringLiteral("name")).toString().trimmed();
    if (s.name.isEmpty())
        s.name = QUrl(s.baseUrl).host();
    QString id = v.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        id = siteIdFromUrl(s.baseUrl);
    QString unique = id;
    for (int n = 2; site(unique); ++n)
        unique = id + QLatin1Char('-') + QString::number(n);
    s.id = unique;
    s.siteaccess = v.value(QStringLiteral("siteaccess")).toString();
    s.clientId = v.value(QStringLiteral("clientId")).toString();
    if (s.clientId.isEmpty())
        s.clientId = QStringLiteral("exponential-app");
    s.loopbackRedirect = v.value(QStringLiteral("loopback")).toBool();
    beginInsertRows({}, rowCount(), rowCount());
    m_sites.append(s);
    endInsertRows();
    save();
    Q_EMIT countChanged();
    return s.id;
}

void SiteManager::remove(const QString &id)
{
    for (int i = 0; i < m_sites.size(); ++i) {
        if (m_sites.at(i).id != id)
            continue;
        if (m_sites.at(i).fromConfig)
            return; // configured sites stay
        beginRemoveRows({}, i, i);
        m_sites.removeAt(i);
        endRemoveRows();
        if (m_default == id)
            m_default = m_sites.isEmpty() ? QString() : m_sites.first().id;
        const bool wasCurrent = m_current == id;
        if (wasCurrent)
            m_current = m_default;
        save();
        Q_EMIT countChanged();
        Q_EMIT siteRemoved(id);
        if (wasCurrent)
            Q_EMIT currentSiteChanged();
        return;
    }
}

void SiteManager::move(int from, int to)
{
    if (from < 0 || to < 0 || from >= m_sites.size() || to >= m_sites.size() || from == to)
        return;
    beginMoveRows({}, from, from, {}, to > from ? to + 1 : to);
    m_sites.move(from, to);
    endMoveRows();
    save();
}

void SiteManager::setDefault(const QString &id)
{
    if (!site(id))
        return;
    m_default = id;
    save();
    Q_EMIT dataChanged(index(0), index(rowCount() - 1), {IsDefaultRole});
}

void SiteManager::update(const QString &id, const QVariantMap &changes)
{
    for (int i = 0; i < m_sites.size(); ++i) {
        auto &s = m_sites[i];
        if (s.id != id)
            continue;
        if (!s.fromConfig && changes.contains(QStringLiteral("name")))
            s.name = changes.value(QStringLiteral("name")).toString();
        if (!s.fromConfig && changes.contains(QStringLiteral("siteaccess")))
            s.siteaccess = changes.value(QStringLiteral("siteaccess")).toString();
        if (changes.contains(QStringLiteral("clientId")))
            s.clientId = changes.value(QStringLiteral("clientId")).toString();
        if (changes.contains(QStringLiteral("loopback")))
            s.loopbackRedirect = changes.value(QStringLiteral("loopback")).toBool();
        save();
        Q_EMIT dataChanged(index(i), index(i));
        if (id == m_current)
            Q_EMIT currentSiteChanged();
        return;
    }
}

QString SiteManager::lastMode(const QString &id) const
{
    return QSettings().value(QStringLiteral("LastMode/") + id, QStringLiteral("reader")).toString();
}

void SiteManager::setLastMode(const QString &id, const QString &mode)
{
    m_settings.setValue(QStringLiteral("LastMode/") + id, mode);
}

} // namespace Exp
