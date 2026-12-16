// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "contentlistmodel.h"
#include "repository.h"
#include "core/appconfig.h"

#include <QJsonObject>

namespace Exp {

Repository *ContentListModel::s_repository = nullptr;

static constexpr int PageSize = 25;

ContentListModel::ContentListModel(QObject *parent)
    : QAbstractListModel(parent)
{
    // Search runs as the user types: 300 ms after the last key, from 2 characters on (spec R4).
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(300);
    connect(&m_debounce, &QTimer::timeout, this, &ContentListModel::reload);
}

int ContentListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_items.size());
}

static QString thumbnailOf(const QJsonObject &item)
{
    const auto alias = AppConfig::builtIn().thumbnailAlias;
    const auto fields = item.value(QStringLiteral("fields")).toObject();
    for (auto it = fields.begin(); it != fields.end(); ++it) {
        const auto o = it.value().toObject();
        if (!o.contains(QStringLiteral("variations")))
            continue;
        for (const auto &v : o.value(QStringLiteral("variations")).toArray()) {
            const auto vo = v.toObject();
            if (vo.value(QStringLiteral("alias")).toString() == alias && !vo.value(QStringLiteral("url")).toString().isEmpty())
                return vo.value(QStringLiteral("url")).toString();
        }
        if (!o.value(QStringLiteral("url")).toString().isEmpty())
            return o.value(QStringLiteral("url")).toString();
    }
    return {};
}

QVariant ContentListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const auto o = m_items.at(index.row()).toObject();
    const auto loc = o.value(QStringLiteral("location")).toObject();
    switch (role) {
    case Qt::DisplayRole:
    case NameRole: return o.value(QStringLiteral("name")).toString();
    case ContentIdRole: return o.value(QStringLiteral("id")).toInt();
    case LocationIdRole: return loc.value(QStringLiteral("id")).toInt(o.value(QStringLiteral("mainLocationId")).toInt());
    case ClassNameRole: return o.value(QStringLiteral("className")).toString();
    case ClassIdentifierRole: return o.value(QStringLiteral("classIdentifier")).toString();
    case ModifiedRole: return o.value(QStringLiteral("modified")).toString();
    case PublishedRole: return o.value(QStringLiteral("published")).toString();
    case ThumbnailRole: {
        const auto t = thumbnailOf(o);
        return s_repository && !t.isEmpty() ? s_repository->image(t) : QString();
    }
    case HiddenRole: return loc.value(QStringLiteral("hidden")).toBool() || loc.value(QStringLiteral("invisible")).toBool();
    case ContainerRole: return s_repository && s_repository->isContainer(o.value(QStringLiteral("classIdentifier")).toString());
    case UrlRole: return o.value(QStringLiteral("url")).toString();
    case ItemRole: return o.toVariantMap();
    }
    return {};
}

QHash<int, QByteArray> ContentListModel::roleNames() const
{
    return {{ContentIdRole, "contentId"},   {LocationIdRole, "locationId"}, {NameRole, "name"},
            {ClassNameRole, "className"},   {ClassIdentifierRole, "classIdentifier"}, {ModifiedRole, "modified"},
            {PublishedRole, "published"},   {ThumbnailRole, "thumbnail"},  {HiddenRole, "hidden"},
            {ContainerRole, "container"},   {UrlRole, "url"},              {ItemRole, "item"}};
}

QVariantMap ContentListModel::get(int row) const
{
    return row >= 0 && row < m_items.size() ? m_items.at(row).toObject().toVariantMap() : QVariantMap();
}

bool ContentListModel::canFetchMore(const QModelIndex &parent) const
{
    return !parent.isValid() && !m_loading && !m_offline && !m_error.isError() && m_items.size() < m_total;
}

void ContentListModel::fetchMore(const QModelIndex &parent)
{
    if (canFetchMore(parent))
        load(int(m_items.size()));
}

#define EXP_SETTER(name, member, type, immediate)                                                                                \
    void ContentListModel::name(type v)                                                                                          \
    {                                                                                                                            \
        if (member == v)                                                                                                         \
            return;                                                                                                              \
        member = v;                                                                                                              \
        Q_EMIT paramsChanged();                                                                                                  \
        if (immediate)                                                                                                           \
            reload();                                                                                                            \
        else                                                                                                                     \
            scheduleReload();                                                                                                    \
    }

EXP_SETTER(setMode, m_mode, const QString &, true)
EXP_SETTER(setLocationId, m_locationId, int, true)
EXP_SETTER(setSearchText, m_q, const QString &, false)
EXP_SETTER(setClasses, m_classes, const QStringList &, true)
EXP_SETTER(setSort, m_sort, const QString &, true)
EXP_SETTER(setOrder, m_order, const QString &, true)
#undef EXP_SETTER

void ContentListModel::scheduleReload()
{
    m_debounce.start();
}

void ContentListModel::reload()
{
    m_debounce.stop();
    ++m_generation;
    beginResetModel();
    m_items = QJsonArray();
    m_total = 0;
    endResetModel();
    m_error = ApiError{};
    m_offline = false;
    m_stale = false;
    if (!s_repository || (m_mode == QStringLiteral("children") && m_locationId <= 0)
        || (m_mode == QStringLiteral("search") && m_q.trimmed().size() < 2)) {
        m_loading = false;
        Q_EMIT stateChanged();
        return;
    }
    load(0);
}

void ContentListModel::load(int offset)
{
    ContentCall c;
    if (m_mode == QStringLiteral("search")) {
        c.op = ContentOp::Search;
        c.q = m_q.trimmed();
    } else {
        c.op = ContentOp::Children;
        c.id = m_locationId;
        c.sort = m_sort;
        c.order = m_order;
    }
    c.classes = m_classes.join(QLatin1Char(','));
    c.limit = PageSize;
    c.offset = offset;
    c.imageAliases = AppConfig::builtIn().thumbnailAlias;
    m_loading = true;
    Q_EMIT stateChanged();
    const int generation = m_generation;
    QPointer<ContentListModel> guard(this);
    s_repository->fetch(s_repository->currentSite(), c, [guard, generation, offset](const QJsonObject &page, bool fromStore, bool final, const ApiError &error) {
        if (!guard || generation != guard->m_generation)
            return;
        if (!error.isError()) {
            guard->applyPage(page, offset, fromStore);
        } else if (error.kind == ApiError::Network && (guard->m_items.size() > offset || guard->m_mode == QStringLiteral("search"))) {
            guard->m_offline = true;
            if (guard->m_mode == QStringLiteral("search") && guard->m_items.isEmpty())
                guard->localSearch();
        } else if (error.kind == ApiError::Network && offset == 0) {
            guard->m_offline = true;
            guard->m_error = error;
        } else {
            guard->m_error = error;
        }
        if (final)
            guard->m_loading = false;
        Q_EMIT guard->stateChanged();
    });
}

void ContentListModel::applyPage(const QJsonObject &page, int offset, bool fromStore)
{
    const auto items = page.value(QStringLiteral("items")).toArray();
    // Replace from `offset` on: the stored page first, then the fresh one.
    if (offset < m_items.size()) {
        beginRemoveRows({}, offset, int(m_items.size()) - 1);
        while (m_items.size() > offset)
            m_items.removeLast();
        endRemoveRows();
    }
    if (!items.isEmpty()) {
        beginInsertRows({}, offset, offset + int(items.size()) - 1);
        for (const auto &i : items)
            m_items.append(i);
        endInsertRows();
    }
    m_total = page.value(QStringLiteral("total")).toInt(int(m_items.size()));
    m_stale = fromStore;
    if (!fromStore) {
        m_fetchedAt = QDateTime::currentDateTimeUtc();
        m_offline = false;
    }
}

void ContentListModel::localSearch()
{
    const auto results = s_repository->localSearch(m_q, 50);
    if (results.isEmpty())
        return;
    beginInsertRows({}, 0, int(results.size()) - 1);
    for (const auto &r : results)
        m_items.append(QJsonObject::fromVariantMap(r.toMap()));
    endInsertRows();
    m_total = int(m_items.size());
}

} // namespace Exp
