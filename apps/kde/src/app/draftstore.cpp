// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "draftstore.h"
#include "sitemanager.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QSaveFile>

namespace Exp {

DraftStore::DraftStore(SiteManager *sites, const QString &directory, QObject *parent)
    : QAbstractListModel(parent)
    , m_sites(sites)
    , m_dir(directory)
{
    QDir().mkpath(m_dir);
    connect(m_sites, &SiteManager::currentSiteChanged, this, &DraftStore::load);
    connect(m_sites, &SiteManager::siteRemoved, this, [this](const QString &id) {
        QFile::remove(m_dir + QStringLiteral("/drafts-%1.json").arg(id));
    });
    load();
}

QString DraftStore::file() const
{
    return m_dir + QStringLiteral("/drafts-%1.json").arg(m_sites->currentSiteId());
}

void DraftStore::load()
{
    beginResetModel();
    QFile f(file());
    m_drafts = f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).array() : QJsonArray();
    endResetModel();
    Q_EMIT changed();
}

void DraftStore::write()
{
    QSaveFile f(file());
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(m_drafts).toJson(QJsonDocument::Compact));
    f.commit();
    QFile::setPermissions(file(), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

QString DraftStore::keyFor(int contentId, const QString &language, int parentLocationId, const QString &localId)
{
    if (contentId > 0)
        return QStringLiteral("c%1-%2").arg(contentId).arg(language);
    return QStringLiteral("new-%1-%2").arg(parentLocationId).arg(localId);
}

int DraftStore::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_drafts.size());
}

QVariant DraftStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_drafts.size())
        return {};
    const auto o = m_drafts.at(index.row()).toObject();
    switch (role) {
    case Qt::DisplayRole:
    case NameRole: return o.value(QStringLiteral("name")).toString();
    case KeyRole: return o.value(QStringLiteral("key")).toString();
    case ContentIdRole: return o.value(QStringLiteral("contentId")).toInt();
    case VersionRole: return o.value(QStringLiteral("version")).toInt();
    case LanguageRole: return o.value(QStringLiteral("language")).toString();
    case ClassIdentifierRole: return o.value(QStringLiteral("classIdentifier")).toString();
    case ModifiedRole: return QDateTime::fromString(o.value(QStringLiteral("modified")).toString(), Qt::ISODate);
    case LocalOnlyRole: return o.value(QStringLiteral("contentId")).toInt() <= 0 || o.value(QStringLiteral("version")).toInt() <= 0;
    case PendingRole: return o.value(QStringLiteral("pending")).toBool();
    case ParentLocationIdRole: return o.value(QStringLiteral("parentLocationId")).toInt();
    case DraftRole: return o.toVariantMap();
    }
    return {};
}

QHash<int, QByteArray> DraftStore::roleNames() const
{
    return {{KeyRole, "draftKey"},           {ContentIdRole, "contentId"},   {VersionRole, "version"},
            {LanguageRole, "language"},      {ClassIdentifierRole, "classIdentifier"}, {NameRole, "name"},
            {ModifiedRole, "modified"},      {LocalOnlyRole, "localOnly"},   {PendingRole, "pending"},
            {ParentLocationIdRole, "parentLocationId"}, {DraftRole, "draft"}};
}

int DraftStore::pendingCount() const
{
    int n = 0;
    for (const auto &d : m_drafts)
        n += d.toObject().value(QStringLiteral("pending")).toBool() ? 1 : 0;
    return n;
}

void DraftStore::save(const QVariantMap &draft)
{
    auto o = QJsonObject::fromVariantMap(draft);
    const auto key = o.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        return;
    o.insert(QStringLiteral("modified"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
    for (int i = 0; i < m_drafts.size(); ++i) {
        if (m_drafts.at(i).toObject().value(QStringLiteral("key")).toString() == key) {
            beginRemoveRows({}, i, i);
            m_drafts.removeAt(i);
            endRemoveRows();
            break;
        }
    }
    beginInsertRows({}, 0, 0);
    m_drafts.prepend(o);
    endInsertRows();
    write();
    Q_EMIT changed();
}

QVariantMap DraftStore::get(const QString &key) const
{
    for (const auto &d : m_drafts) {
        if (d.toObject().value(QStringLiteral("key")).toString() == key)
            return d.toObject().toVariantMap();
    }
    return {};
}

void DraftStore::remove(const QString &key)
{
    for (int i = 0; i < m_drafts.size(); ++i) {
        if (m_drafts.at(i).toObject().value(QStringLiteral("key")).toString() == key) {
            beginRemoveRows({}, i, i);
            m_drafts.removeAt(i);
            endRemoveRows();
            write();
            Q_EMIT changed();
            return;
        }
    }
}

QVariantList DraftStore::pending() const
{
    QVariantList out;
    // oldest first: sent in the order they were made
    for (auto i = m_drafts.size() - 1; i >= 0; --i) {
        const auto o = m_drafts.at(i).toObject();
        if (o.value(QStringLiteral("pending")).toBool())
            out.append(o.toVariantMap());
    }
    return out;
}

} // namespace Exp
