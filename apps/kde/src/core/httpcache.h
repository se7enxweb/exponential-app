// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QByteArray>
#include <QDateTime>
#include <QList>
#include <QString>
#include <QVariantList>
#include <optional>

class QSqlQuery;

namespace Exp {

/**
 * The offline store of docs/spec.md section 8: every answer read, with its ETag, in one SQLite file per user profile.
 * Key: site + method + path + query + user id. Least recently used unpinned entries are evicted above the limit;
 * pinned entries never are. Entries fetched with a token are "private" and go when that site signs out.
 */
class HttpCache
{
public:
    struct Entry {
        QString key;
        QString siteId;
        QString userId;
        QString url;
        QByteArray etag;
        QByteArray body;
        QDateTime fetchedAt;
        bool pinned = false;
        bool isPrivate = false;
        QString title;      // for local search and the Offline list
        QString searchText; // names and plain text of the answer
        qint64 bytes() const { return body.size() + etag.size() + url.size() + searchText.size(); }
    };

    /** path: the SQLite file (":memory:" in tests). */
    explicit HttpCache(const QString &path);
    ~HttpCache();
    HttpCache(const HttpCache &) = delete;
    HttpCache &operator=(const HttpCache &) = delete;

    bool isOpen() const;

    static QString makeKey(const QString &siteId, const QString &method, const QString &pathAndQuery, const QString &userId);

    std::optional<Entry> get(const QString &key, bool touch = true);
    void put(const Entry &e);
    /** A 304 answer: the stored body is current again. */
    void revalidated(const QString &key, const QDateTime &when = QDateTime::currentDateTimeUtc());
    void setPinned(const QString &key, bool pinned);
    bool isPinned(const QString &key);

    qint64 totalBytes();
    qint64 limitBytes() const { return m_limit; }
    void setLimitBytes(qint64 bytes);
    /** Removes least recently used unpinned entries until the total is within the limit. */
    int evict();

    int purgePrivate(const QString &siteId);
    int clearSite(const QString &siteId, bool includePinned);
    int clearAll(bool includePinned);

    QList<Entry> pinned(const QString &siteId);
    /** Local search of the offline store: entries of the site whose title or text contains every word. */
    QList<Entry> search(const QString &siteId, const QString &query, int limit = 50);
    qint64 siteBytes(const QString &siteId);

private:
    QString m_connection;
    qint64 m_limit = 200LL * 1024 * 1024;
    qint64 m_clock = 0; // monotonic access counter (LRU order independent of wall clock)
    Entry read(QSqlQuery &q) const;
};

} // namespace Exp
