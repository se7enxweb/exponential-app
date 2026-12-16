// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QTimer>
#include <QUrl>

namespace Exp {

class Repository;

/**
 * E4: images uploaded with uploadImage (GraphQL multipart) into a folder, one after the other, with progress per file.
 * A failed upload is retried after 5 s, 30 s, 2 min and 10 min, then waits for "Retry" (spec 8).
 */
class UploadQueue : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ rowCount NOTIFY changed)
    Q_PROPERTY(int activeCount READ activeCount NOTIFY changed)

public:
    enum Roles { FileNameRole = Qt::UserRole + 1, PathRole, StateRole, ProgressRole, ErrorRole, NodeIdRole, AttemptsRole, NextRetryRole };

    explicit UploadQueue(Repository *repo, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int activeCount() const;

    /** items: [{path or url, name, alt, decorative}] */
    Q_INVOKABLE void enqueue(const QVariantList &items, int parentLocationId, const QString &language);
    Q_INVOKABLE void retry(int row);
    Q_INVOKABLE void removeAt(int row);
    Q_INVOKABLE void clearFinished();
    Q_INVOKABLE static QString localPath(const QUrl &url) { return url.toLocalFile(); }

Q_SIGNALS:
    void changed();
    void uploaded(const QString &name, int nodeId);

private:
    struct Item {
        QString path, name, alt, language;
        bool decorative = false;
        int parent = 0;
        QString state = QStringLiteral("waiting"); // waiting, uploading, done, failed, retrying
        double progress = 0;
        QString error;
        int nodeId = 0;
        int attempts = 0;
        qint64 nextRetry = 0;
    };
    void pump();
    void update(int row);

    Repository *m_repo;
    QList<Item> m_items;
    bool m_running = false;
    QTimer m_retry;
};

} // namespace Exp
