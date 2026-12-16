// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QJsonArray>
#include <QJsonObject>

namespace Exp {

class SiteManager;

/**
 * E1 "My drafts" from local knowledge (gap G3: the server lists no drafts across objects): every draft the app created
 * or opened, its autosaved form (every 5 s, spec E3) and the pending saves made offline (sent in order when online).
 * One JSON file per site in the application data folder; no tokens, only content the user typed.
 */
class DraftStore : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ rowCount NOTIFY changed)
    Q_PROPERTY(int pendingCount READ pendingCount NOTIFY changed)

public:
    enum Roles { KeyRole = Qt::UserRole + 1, ContentIdRole, VersionRole, LanguageRole, ClassIdentifierRole, NameRole, ModifiedRole,
                 LocalOnlyRole, PendingRole, ParentLocationIdRole, DraftRole };

    DraftStore(SiteManager *sites, const QString &directory, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int pendingCount() const;

    /** draft: {key, contentId, version, language, classIdentifier, name, parentLocationId, values {identifier: string}, pending} */
    Q_INVOKABLE void save(const QVariantMap &draft);
    Q_INVOKABLE QVariantMap get(const QString &key) const;
    Q_INVOKABLE void remove(const QString &key);
    Q_INVOKABLE QVariantList pending() const;

    static QString keyFor(int contentId, const QString &language, int parentLocationId, const QString &localId);

Q_SIGNALS:
    void changed();

private:
    void load();
    void write();
    QString file() const;

    SiteManager *m_sites;
    QString m_dir;
    QJsonArray m_drafts; // newest first
};

} // namespace Exp
