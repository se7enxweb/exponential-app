// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/apierror.h"

#include <QAbstractListModel>
#include <QDateTime>
#include <QJsonArray>
#include <QPointer>
#include <QTimer>

namespace Exp {

class Repository;

/**
 * Children of a location (R1, R2) or search results (R4), paginated with limit 25 and loaded as the view scrolls.
 * The first page comes from the offline store at once and is refreshed from the site.
 */
class ContentListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString mode READ mode WRITE setMode NOTIFY paramsChanged)          // children | search
    Q_PROPERTY(int locationId READ locationId WRITE setLocationId NOTIFY paramsChanged)
    Q_PROPERTY(QString searchText READ searchText WRITE setSearchText NOTIFY paramsChanged)
    Q_PROPERTY(QStringList classes READ classes WRITE setClasses NOTIFY paramsChanged)
    Q_PROPERTY(QString sort READ sort WRITE setSort NOTIFY paramsChanged)        // "" (the location's own), name, published, modified
    Q_PROPERTY(QString order READ order WRITE setOrder NOTIFY paramsChanged)     // asc | desc
    Q_PROPERTY(int total READ total NOTIFY stateChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY stateChanged)
    Q_PROPERTY(bool offline READ offline NOTIFY stateChanged)
    Q_PROPERTY(bool stale READ stale NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap error READ error NOTIFY stateChanged)
    Q_PROPERTY(bool hasError READ hasError NOTIFY stateChanged)
    Q_PROPERTY(QDateTime fetchedAt READ fetchedAt NOTIFY stateChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY stateChanged)

public:
    enum Roles { ContentIdRole = Qt::UserRole + 1, LocationIdRole, NameRole, ClassNameRole, ClassIdentifierRole, ModifiedRole,
                 PublishedRole, ThumbnailRole, HiddenRole, ContainerRole, UrlRole, ItemRole };

    explicit ContentListModel(QObject *parent = nullptr);
    static Repository *s_repository;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    bool canFetchMore(const QModelIndex &parent) const override;
    void fetchMore(const QModelIndex &parent) override;

    QString mode() const { return m_mode; }
    void setMode(const QString &m);
    int locationId() const { return m_locationId; }
    void setLocationId(int id);
    QString searchText() const { return m_q; }
    void setSearchText(const QString &q);
    QStringList classes() const { return m_classes; }
    void setClasses(const QStringList &c);
    QString sort() const { return m_sort; }
    void setSort(const QString &s);
    QString order() const { return m_order; }
    void setOrder(const QString &o);
    int total() const { return m_total; }
    bool loading() const { return m_loading; }
    bool offline() const { return m_offline; }
    bool stale() const { return m_stale; }
    QVariantMap error() const { return m_error.isError() ? m_error.toVariant() : QVariantMap(); }
    bool hasError() const { return m_error.isError(); }
    QDateTime fetchedAt() const { return m_fetchedAt; }

    Q_INVOKABLE void reload();
    Q_INVOKABLE QVariantMap get(int row) const;

Q_SIGNALS:
    void paramsChanged();
    void stateChanged();

private:
    void scheduleReload();
    void load(int offset);
    void applyPage(const QJsonObject &page, int offset, bool fromStore);
    void localSearch();

    QString m_mode = QStringLiteral("children");
    int m_locationId = 0;
    QString m_q;
    QStringList m_classes;
    QString m_sort;
    QString m_order;
    QJsonArray m_items;
    int m_total = 0;
    bool m_loading = false;
    bool m_offline = false;
    bool m_stale = false;
    ApiError m_error;
    QDateTime m_fetchedAt;
    int m_generation = 0;
    QTimer m_debounce;
};

} // namespace Exp
