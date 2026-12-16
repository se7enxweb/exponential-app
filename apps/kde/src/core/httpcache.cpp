// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "httpcache.h"

#include <QAtomicInt>
#include <QDir>
#include <QFileInfo>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QVariant>

namespace Exp {

static QAtomicInt s_counter;

HttpCache::HttpCache(const QString &path)
    : m_connection(QStringLiteral("exp-http-cache-%1").arg(s_counter.fetchAndAddRelaxed(1)))
{
    if (path != QStringLiteral(":memory:"))
        QDir().mkpath(QFileInfo(path).absolutePath());
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), m_connection);
    db.setDatabaseName(path);
    if (!db.open()) {
        qWarning("offline store: %s", qPrintable(db.lastError().text()));
        return;
    }
    QSqlQuery q(db);
    q.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
    q.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
    q.exec(QStringLiteral("CREATE TABLE IF NOT EXISTS entry ("
                          " key TEXT PRIMARY KEY, site TEXT NOT NULL, user TEXT NOT NULL, url TEXT NOT NULL,"
                          " etag BLOB, body BLOB NOT NULL, fetched INTEGER NOT NULL, used INTEGER NOT NULL,"
                          " bytes INTEGER NOT NULL, pinned INTEGER NOT NULL DEFAULT 0, private INTEGER NOT NULL DEFAULT 0,"
                          " title TEXT, text TEXT)"));
    q.exec(QStringLiteral("CREATE INDEX IF NOT EXISTS entry_site ON entry(site)"));
    q.exec(QStringLiteral("CREATE INDEX IF NOT EXISTS entry_used ON entry(pinned, used)"));
    if (q.exec(QStringLiteral("SELECT COALESCE(MAX(used), 0) FROM entry")) && q.next())
        m_clock = q.value(0).toLongLong();
}

HttpCache::~HttpCache()
{
    {
        auto db = QSqlDatabase::database(m_connection, false);
        if (db.isOpen())
            db.close();
    }
    QSqlDatabase::removeDatabase(m_connection);
}

bool HttpCache::isOpen() const
{
    return QSqlDatabase::database(m_connection, false).isOpen();
}

QString HttpCache::makeKey(const QString &siteId, const QString &method, const QString &pathAndQuery, const QString &userId)
{
    return siteId + QLatin1Char('\x1f') + method.toUpper() + QLatin1Char('\x1f') + pathAndQuery + QLatin1Char('\x1f')
        + (userId.isEmpty() ? QStringLiteral("anonymous") : userId);
}

HttpCache::Entry HttpCache::read(QSqlQuery &q) const
{
    Entry e;
    e.key = q.value(0).toString();
    e.siteId = q.value(1).toString();
    e.userId = q.value(2).toString();
    e.url = q.value(3).toString();
    e.etag = q.value(4).toByteArray();
    e.body = q.value(5).toByteArray();
    e.fetchedAt = QDateTime::fromSecsSinceEpoch(q.value(6).toLongLong(), QTimeZone::UTC);
    e.pinned = q.value(7).toBool();
    e.isPrivate = q.value(8).toBool();
    e.title = q.value(9).toString();
    e.searchText = q.value(10).toString();
    return e;
}

static const char *s_columns = "key, site, user, url, etag, body, fetched, pinned, private, title, text";

std::optional<HttpCache::Entry> HttpCache::get(const QString &key, bool touch)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("SELECT %1 FROM entry WHERE key = ?").arg(QLatin1String(s_columns)));
    q.addBindValue(key);
    if (!q.exec() || !q.next())
        return std::nullopt;
    auto e = read(q);
    if (touch) {
        QSqlQuery u(QSqlDatabase::database(m_connection));
        u.prepare(QStringLiteral("UPDATE entry SET used = ? WHERE key = ?"));
        u.addBindValue(++m_clock);
        u.addBindValue(key);
        u.exec();
    }
    return e;
}

void HttpCache::put(const Entry &e)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    // A new answer keeps the pin of the entry it replaces.
    q.prepare(QStringLiteral("INSERT INTO entry (key, site, user, url, etag, body, fetched, used, bytes, pinned, private, title, text)"
                             " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
                             " ON CONFLICT(key) DO UPDATE SET url = excluded.url, etag = excluded.etag, body = excluded.body,"
                             " fetched = excluded.fetched, used = excluded.used, bytes = excluded.bytes,"
                             " pinned = MAX(entry.pinned, excluded.pinned), private = excluded.private,"
                             " title = excluded.title, text = excluded.text"));
    q.addBindValue(e.key);
    q.addBindValue(e.siteId);
    q.addBindValue(e.userId.isEmpty() ? QStringLiteral("anonymous") : e.userId);
    q.addBindValue(e.url);
    q.addBindValue(e.etag);
    q.addBindValue(e.body);
    q.addBindValue((e.fetchedAt.isValid() ? e.fetchedAt : QDateTime::currentDateTimeUtc()).toSecsSinceEpoch());
    q.addBindValue(++m_clock);
    q.addBindValue(e.bytes());
    q.addBindValue(e.pinned ? 1 : 0);
    q.addBindValue(e.isPrivate ? 1 : 0);
    q.addBindValue(e.title);
    q.addBindValue(e.searchText);
    if (!q.exec())
        qWarning("offline store: %s", qPrintable(q.lastError().text()));
}

void HttpCache::revalidated(const QString &key, const QDateTime &when)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("UPDATE entry SET fetched = ?, used = ? WHERE key = ?"));
    q.addBindValue(when.toSecsSinceEpoch());
    q.addBindValue(++m_clock);
    q.addBindValue(key);
    q.exec();
}

void HttpCache::setPinned(const QString &key, bool pinned)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("UPDATE entry SET pinned = ? WHERE key = ?"));
    q.addBindValue(pinned ? 1 : 0);
    q.addBindValue(key);
    q.exec();
}

bool HttpCache::isPinned(const QString &key)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("SELECT pinned FROM entry WHERE key = ?"));
    q.addBindValue(key);
    return q.exec() && q.next() && q.value(0).toBool();
}

qint64 HttpCache::totalBytes()
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    return q.exec(QStringLiteral("SELECT COALESCE(SUM(bytes), 0) FROM entry")) && q.next() ? q.value(0).toLongLong() : 0;
}

qint64 HttpCache::siteBytes(const QString &siteId)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("SELECT COALESCE(SUM(bytes), 0) FROM entry WHERE site = ?"));
    q.addBindValue(siteId);
    return q.exec() && q.next() ? q.value(0).toLongLong() : 0;
}

void HttpCache::setLimitBytes(qint64 bytes)
{
    m_limit = qBound<qint64>(50LL * 1024 * 1024, bytes, 2048LL * 1024 * 1024);
    evict();
}

int HttpCache::evict()
{
    qint64 total = totalBytes();
    if (total <= m_limit)
        return 0;
    auto db = QSqlDatabase::database(m_connection);
    QSqlQuery q(db);
    q.exec(QStringLiteral("SELECT key, bytes FROM entry WHERE pinned = 0 ORDER BY used ASC"));
    QStringList victims;
    while (total > m_limit && q.next()) {
        victims.append(q.value(0).toString());
        total -= q.value(1).toLongLong();
    }
    db.transaction();
    QSqlQuery d(db);
    d.prepare(QStringLiteral("DELETE FROM entry WHERE key = ?"));
    for (const auto &k : std::as_const(victims)) {
        d.addBindValue(k);
        d.exec();
    }
    db.commit();
    return int(victims.size());
}

int HttpCache::purgePrivate(const QString &siteId)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("DELETE FROM entry WHERE site = ? AND private = 1"));
    q.addBindValue(siteId);
    q.exec();
    return q.numRowsAffected();
}

int HttpCache::clearSite(const QString &siteId, bool includePinned)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(includePinned ? QStringLiteral("DELETE FROM entry WHERE site = ?") : QStringLiteral("DELETE FROM entry WHERE site = ? AND pinned = 0"));
    q.addBindValue(siteId);
    q.exec();
    return q.numRowsAffected();
}

int HttpCache::clearAll(bool includePinned)
{
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.exec(includePinned ? QStringLiteral("DELETE FROM entry") : QStringLiteral("DELETE FROM entry WHERE pinned = 0"));
    return q.numRowsAffected();
}

QList<HttpCache::Entry> HttpCache::pinned(const QString &siteId)
{
    QList<Entry> out;
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(QStringLiteral("SELECT %1 FROM entry WHERE site = ? AND pinned = 1 ORDER BY title COLLATE NOCASE").arg(QLatin1String(s_columns)));
    q.addBindValue(siteId);
    if (q.exec()) {
        while (q.next())
            out.append(read(q));
    }
    return out;
}

QList<HttpCache::Entry> HttpCache::search(const QString &siteId, const QString &query, int limit)
{
    QList<Entry> out;
    const auto words = query.simplified().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (words.isEmpty())
        return out;
    QString sql = QStringLiteral("SELECT %1 FROM entry WHERE site = ? AND title <> ''").arg(QLatin1String(s_columns));
    for (int i = 0; i < words.size(); ++i)
        sql += QStringLiteral(" AND (title LIKE ? ESCAPE '\\' OR text LIKE ? ESCAPE '\\')");
    sql += QStringLiteral(" ORDER BY used DESC LIMIT ?");
    QSqlQuery q(QSqlDatabase::database(m_connection));
    q.prepare(sql);
    q.addBindValue(siteId);
    for (auto w : words) {
        w.replace(QLatin1Char('\\'), QStringLiteral("\\\\")).replace(QLatin1Char('%'), QStringLiteral("\\%")).replace(QLatin1Char('_'), QStringLiteral("\\_"));
        const QString like = QLatin1Char('%') + w + QLatin1Char('%');
        q.addBindValue(like);
        q.addBindValue(like);
    }
    q.addBindValue(limit);
    if (q.exec()) {
        while (q.next())
            out.append(read(q));
    }
    return out;
}

} // namespace Exp
