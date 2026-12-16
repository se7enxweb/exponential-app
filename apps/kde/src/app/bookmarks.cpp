// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "bookmarks.h"
#include "sitemanager.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>

namespace Exp {

Bookmarks::Bookmarks(SiteManager *sites, const QString &directory, QObject *parent)
    : QAbstractListModel(parent)
    , m_sites(sites)
    , m_dir(directory)
{
    QDir().mkpath(m_dir);
    connect(m_sites, &SiteManager::currentSiteChanged, this, &Bookmarks::load);
    connect(m_sites, &SiteManager::siteRemoved, this, [this](const QString &id) {
        QFile::remove(m_dir + QStringLiteral("/saved-%1.json").arg(id));
    });
    load();
}

QString Bookmarks::file() const
{
    return m_dir + QStringLiteral("/saved-%1.json").arg(m_sites->currentSiteId());
}

void Bookmarks::load()
{
    beginResetModel();
    QFile f(file());
    const auto o = f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    m_items = o.value(QStringLiteral("bookmarks")).toArray();
    m_recent.clear();
    for (const auto &r : o.value(QStringLiteral("recentSearches")).toArray())
        m_recent.append(r.toString());
    endResetModel();
    Q_EMIT changed();
    Q_EMIT recentChanged();
}

void Bookmarks::write()
{
    QSaveFile f(file());
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject{{QStringLiteral("bookmarks"), m_items},
                                      {QStringLiteral("recentSearches"), QJsonArray::fromStringList(m_recent)}})
                .toJson(QJsonDocument::Compact));
    f.commit();
}

int Bookmarks::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_items.size());
}

QVariant Bookmarks::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const auto o = m_items.at(index.row()).toObject();
    switch (role) {
    case Qt::DisplayRole:
    case NameRole: return o.value(QStringLiteral("name")).toString();
    case ContentIdRole: return o.value(QStringLiteral("contentId")).toInt();
    case LocationIdRole: return o.value(QStringLiteral("locationId")).toInt();
    case ClassNameRole: return o.value(QStringLiteral("className")).toString();
    case AddedAtRole: return QDateTime::fromString(o.value(QStringLiteral("addedAt")).toString(), Qt::ISODate);
    }
    return {};
}

QHash<int, QByteArray> Bookmarks::roleNames() const
{
    return {{ContentIdRole, "contentId"}, {LocationIdRole, "locationId"}, {NameRole, "name"}, {ClassNameRole, "className"},
            {AddedAtRole, "addedAt"}};
}

bool Bookmarks::contains(int contentId) const
{
    for (const auto &i : m_items) {
        if (i.toObject().value(QStringLiteral("contentId")).toInt() == contentId)
            return true;
    }
    return false;
}

void Bookmarks::add(int contentId, int locationId, const QString &name, const QString &className)
{
    if (contentId <= 0 || contains(contentId))
        return;
    beginInsertRows({}, 0, 0);
    m_items.prepend(QJsonObject{{QStringLiteral("siteId"), m_sites->currentSiteId()},
                                {QStringLiteral("contentId"), contentId},
                                {QStringLiteral("locationId"), locationId},
                                {QStringLiteral("name"), name},
                                {QStringLiteral("className"), className},
                                {QStringLiteral("addedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate)}});
    endInsertRows();
    write();
    Q_EMIT changed();
}

void Bookmarks::remove(int contentId)
{
    for (int i = 0; i < m_items.size(); ++i) {
        if (m_items.at(i).toObject().value(QStringLiteral("contentId")).toInt() == contentId) {
            beginRemoveRows({}, i, i);
            m_items.removeAt(i);
            endRemoveRows();
            write();
            Q_EMIT changed();
            return;
        }
    }
}

void Bookmarks::toggle(int contentId, int locationId, const QString &name, const QString &className)
{
    if (contains(contentId))
        remove(contentId);
    else
        add(contentId, locationId, name, className);
}

void Bookmarks::addRecentSearch(const QString &q)
{
    const auto t = q.simplified();
    if (t.size() < 2)
        return;
    m_recent.removeAll(t);
    m_recent.prepend(t);
    while (m_recent.size() > 20)
        m_recent.removeLast();
    write();
    Q_EMIT recentChanged();
}

void Bookmarks::clearRecentSearches()
{
    m_recent.clear();
    write();
    Q_EMIT recentChanged();
}

} // namespace Exp
