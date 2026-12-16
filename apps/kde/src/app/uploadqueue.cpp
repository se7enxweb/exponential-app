// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "uploadqueue.h"
#include "repository.h"

#include <QDateTime>
#include <QFileInfo>
#include <QJsonObject>
#include <QPointer>

namespace Exp {

static const int s_backoff[] = {5, 30, 120, 600};

UploadQueue::UploadQueue(Repository *repo, QObject *parent)
    : QAbstractListModel(parent)
    , m_repo(repo)
{
    m_retry.setInterval(1000);
    connect(&m_retry, &QTimer::timeout, this, &UploadQueue::pump);
}

int UploadQueue::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_items.size());
}

QVariant UploadQueue::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const auto &i = m_items.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case FileNameRole: return i.name.isEmpty() ? QFileInfo(i.path).fileName() : i.name;
    case PathRole: return i.path;
    case StateRole: return i.state;
    case ProgressRole: return i.progress;
    case ErrorRole: return i.error;
    case NodeIdRole: return i.nodeId;
    case AttemptsRole: return i.attempts;
    case NextRetryRole: return i.nextRetry > 0 ? QDateTime::fromMSecsSinceEpoch(i.nextRetry) : QDateTime();
    }
    return {};
}

QHash<int, QByteArray> UploadQueue::roleNames() const
{
    return {{FileNameRole, "fileName"}, {PathRole, "path"},   {StateRole, "state"},       {ProgressRole, "progress"},
            {ErrorRole, "error"},       {NodeIdRole, "nodeId"}, {AttemptsRole, "attempts"}, {NextRetryRole, "nextRetry"}};
}

int UploadQueue::activeCount() const
{
    int n = 0;
    for (const auto &i : m_items)
        n += (i.state == QStringLiteral("done")) ? 0 : 1;
    return n;
}

void UploadQueue::enqueue(const QVariantList &items, int parentLocationId, const QString &language)
{
    if (items.isEmpty())
        return;
    beginInsertRows({}, int(m_items.size()), int(m_items.size() + items.size()) - 1);
    for (const auto &v : items) {
        const auto m = v.toMap();
        Item i;
        i.path = m.value(QStringLiteral("path")).toString();
        if (i.path.startsWith(QStringLiteral("file:")))
            i.path = QUrl(i.path).toLocalFile();
        i.name = m.value(QStringLiteral("name")).toString();
        i.alt = m.value(QStringLiteral("alt")).toString();
        i.decorative = m.value(QStringLiteral("decorative")).toBool();
        i.parent = parentLocationId;
        i.language = language;
        m_items.append(i);
    }
    endInsertRows();
    Q_EMIT changed();
    pump();
}

void UploadQueue::update(int row)
{
    Q_EMIT dataChanged(index(row), index(row));
    Q_EMIT changed();
}

void UploadQueue::retry(int row)
{
    if (row < 0 || row >= m_items.size() || m_items.at(row).state != QStringLiteral("failed"))
        return;
    m_items[row].state = QStringLiteral("waiting");
    m_items[row].attempts = 0;
    m_items[row].nextRetry = 0;
    update(row);
    pump();
}

void UploadQueue::removeAt(int row)
{
    if (row < 0 || row >= m_items.size() || m_items.at(row).state == QStringLiteral("uploading"))
        return;
    beginRemoveRows({}, row, row);
    m_items.removeAt(row);
    endRemoveRows();
    Q_EMIT changed();
}

void UploadQueue::clearFinished()
{
    for (auto i = m_items.size() - 1; i >= 0; --i) {
        if (m_items.at(i).state == QStringLiteral("done"))
            removeAt(int(i));
    }
}

void UploadQueue::pump()
{
    if (m_running)
        return;
    const auto now = QDateTime::currentMSecsSinceEpoch();
    int row = -1;
    bool waitingRetry = false;
    for (int i = 0; i < m_items.size(); ++i) {
        const auto &it = m_items.at(i);
        if (it.state == QStringLiteral("waiting") || (it.state == QStringLiteral("retrying") && it.nextRetry <= now)) {
            row = i;
            break;
        }
        waitingRetry |= it.state == QStringLiteral("retrying");
    }
    if (row < 0) {
        if (waitingRetry)
            m_retry.start();
        else
            m_retry.stop();
        return;
    }
    m_running = true;
    auto &item = m_items[row];
    item.state = QStringLiteral("uploading");
    item.progress = 0;
    item.error.clear();
    update(row);

    QVariantMap vars{{QStringLiteral("parentId"), item.parent}, {QStringLiteral("publish"), true}};
    if (!item.name.isEmpty())
        vars.insert(QStringLiteral("name"), item.name);
    if (!item.decorative && !item.alt.isEmpty())
        vars.insert(QStringLiteral("alt"), item.alt);
    if (!item.language.isEmpty())
        vars.insert(QStringLiteral("language"), item.language);
    QPointer<UploadQueue> self(this);
    const QString path = item.path;
    auto findRow = [self, path]() {
        for (int i = 0; self && i < self->m_items.size(); ++i) {
            if (self->m_items.at(i).path == path && self->m_items.at(i).state == QStringLiteral("uploading"))
                return i;
        }
        return -1;
    };
    m_repo->api()->graphql(m_repo->currentSite(), ApiClient::document(QStringLiteral("UploadImage")), vars,
        [self, findRow](const Response &r) {
            if (!self)
                return;
            self->m_running = false;
            const int row = findRow();
            if (row >= 0) {
                auto &it = self->m_items[row];
                if (!r.error.isError()) {
                    const auto payload = r.json().value(QStringLiteral("data")).toObject().value(QStringLiteral("uploadImage")).toObject();
                    it.state = QStringLiteral("done");
                    it.progress = 1;
                    it.nodeId = payload.value(QStringLiteral("nodeId")).toInt();
                    Q_EMIT self->uploaded(it.name.isEmpty() ? QFileInfo(it.path).fileName() : it.name, it.nodeId);
                } else {
                    const bool transient = r.error.kind == ApiError::Network || r.error.kind == ApiError::Server
                        || r.error.kind == ApiError::RateLimited;
                    it.error = r.error.kindName();
                    if (transient && it.attempts < 4) {
                        const int wait = r.error.retryAfter > 0 ? r.error.retryAfter : s_backoff[it.attempts];
                        it.attempts++;
                        it.state = QStringLiteral("retrying");
                        it.nextRetry = QDateTime::currentMSecsSinceEpoch() + wait * 1000LL;
                    } else {
                        it.state = QStringLiteral("failed");
                    }
                }
                self->update(row);
            }
            self->pump();
        },
        {ApiClient::Upload{QStringLiteral("file"), path, QString()}},
        [self, findRow](qint64 sent, qint64 total) {
            if (!self || total <= 0)
                return;
            const int row = findRow();
            if (row >= 0) {
                self->m_items[row].progress = double(sent) / double(total);
                Q_EMIT self->dataChanged(self->index(row), self->index(row), {ProgressRole});
            }
        });
}

} // namespace Exp
