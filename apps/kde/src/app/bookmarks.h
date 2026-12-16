// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QJsonArray>
#include <QStringList>

namespace Exp {

class SiteManager;

/** R5 bookmarks, local per site (spec 5.3 Bookmark). Server bookmarks (set "bookmarks") are L for Linux. */
class Bookmarks : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ rowCount NOTIFY changed)
    Q_PROPERTY(QStringList recentSearches READ recentSearches NOTIFY recentChanged)

public:
    enum Roles { ContentIdRole = Qt::UserRole + 1, LocationIdRole, NameRole, ClassNameRole, AddedAtRole };

    Bookmarks(SiteManager *sites, const QString &directory, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE bool contains(int contentId) const;
    Q_INVOKABLE void add(int contentId, int locationId, const QString &name, const QString &className);
    Q_INVOKABLE void remove(int contentId);
    Q_INVOKABLE void toggle(int contentId, int locationId, const QString &name, const QString &className);

    QStringList recentSearches() const { return m_recent; }
    /** Recent searches of R4: at most 20, newest first, per site. */
    Q_INVOKABLE void addRecentSearch(const QString &q);
    Q_INVOKABLE void clearRecentSearches();

Q_SIGNALS:
    void changed();
    void recentChanged();

private:
    void load();
    void write();
    QString file() const;

    SiteManager *m_sites;
    QString m_dir;
    QJsonArray m_items;
    QStringList m_recent;
};

} // namespace Exp
