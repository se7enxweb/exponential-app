// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The offline policy of docs/spec.md section 8: ETag, LRU eviction of unpinned entries, pins, sign-out purge, search.
#include "core/httpcache.h"

#include <QTemporaryDir>
#include <QTest>

using namespace Exp;

class HttpCacheTest : public QObject
{
    Q_OBJECT

    static HttpCache::Entry entry(const QString &site, const QString &path, int bytes, bool isPrivate = false, const QString &title = {})
    {
        HttpCache::Entry e;
        e.siteId = site;
        e.key = HttpCache::makeKey(site, QStringLiteral("GET"), path, isPrivate ? QStringLiteral("s-1") : QString());
        e.url = path;
        e.etag = "\"" + path.toLatin1() + "\"";
        e.body = QByteArray(bytes, 'x');
        e.isPrivate = isPrivate;
        e.title = title;
        e.searchText = title;
        return e;
    }

private Q_SLOTS:
    void keys()
    {
        QVERIFY(HttpCache::makeKey(QStringLiteral("a"), QStringLiteral("get"), QStringLiteral("/x"), QString())
                == HttpCache::makeKey(QStringLiteral("a"), QStringLiteral("GET"), QStringLiteral("/x"), QStringLiteral("anonymous")));
        QVERIFY(HttpCache::makeKey(QStringLiteral("a"), QStringLiteral("GET"), QStringLiteral("/x"), QStringLiteral("s-1"))
                != HttpCache::makeKey(QStringLiteral("a"), QStringLiteral("GET"), QStringLiteral("/x"), QString()));
        QVERIFY(HttpCache::makeKey(QStringLiteral("a"), QStringLiteral("GET"), QStringLiteral("/x"), QString())
                != HttpCache::makeKey(QStringLiteral("b"), QStringLiteral("GET"), QStringLiteral("/x"), QString()));
    }

    void putGetRevalidate()
    {
        HttpCache c(QStringLiteral(":memory:"));
        QVERIFY(c.isOpen());
        auto e = entry(QStringLiteral("demo"), QStringLiteral("/locations/2"), 100);
        e.fetchedAt = QDateTime::currentDateTimeUtc().addSecs(-3600);
        c.put(e);
        auto got = c.get(e.key);
        QVERIFY(got);
        QCOMPARE(got->etag, e.etag);
        QCOMPARE(got->body.size(), 100);
        QVERIFY(got->fetchedAt.secsTo(QDateTime::currentDateTimeUtc()) >= 3599);
        c.revalidated(e.key);
        got = c.get(e.key);
        QVERIFY(got->fetchedAt.secsTo(QDateTime::currentDateTimeUtc()) < 5);
        QVERIFY(!c.get(QStringLiteral("missing")));
    }

    void lruKeepsPinned()
    {
        HttpCache c(QStringLiteral(":memory:"));
        c.setLimitBytes(50LL * 1024 * 1024); // the lowest limit S1 offers
        const int mb = 1024 * 1024;
        auto pinned = entry(QStringLiteral("demo"), QStringLiteral("/pinned"), 20 * mb);
        pinned.pinned = true;
        c.put(pinned);
        for (int i = 0; i < 6; ++i)
            c.put(entry(QStringLiteral("demo"), QStringLiteral("/item/%1").arg(i), 10 * mb));
        // touch item 0 so it is recently used
        QVERIFY(c.get(HttpCache::makeKey(QStringLiteral("demo"), QStringLiteral("GET"), QStringLiteral("/item/0"), QString())));
        const int evicted = c.evict();
        QVERIFY(evicted >= 3);
        QVERIFY(c.totalBytes() <= c.limitBytes());
        QVERIFY(c.get(pinned.key, false));
        QVERIFY(c.get(HttpCache::makeKey(QStringLiteral("demo"), QStringLiteral("GET"), QStringLiteral("/item/0"), QString()), false));
        QVERIFY(!c.get(HttpCache::makeKey(QStringLiteral("demo"), QStringLiteral("GET"), QStringLiteral("/item/1"), QString()), false));
    }

    void replacingKeepsPin()
    {
        HttpCache c(QStringLiteral(":memory:"));
        auto e = entry(QStringLiteral("demo"), QStringLiteral("/a"), 10);
        c.put(e);
        c.setPinned(e.key, true);
        e.body = "new";
        c.put(e);
        QVERIFY(c.isPinned(e.key));
        QCOMPARE(c.get(e.key)->body, QByteArray("new"));
        c.setPinned(e.key, false);
        QVERIFY(!c.isPinned(e.key));
    }

    void signOutPurgesPrivate()
    {
        HttpCache c(QStringLiteral(":memory:"));
        c.put(entry(QStringLiteral("demo"), QStringLiteral("/public"), 10));
        c.put(entry(QStringLiteral("demo"), QStringLiteral("/private"), 10, true));
        c.put(entry(QStringLiteral("other"), QStringLiteral("/private"), 10, true));
        QCOMPARE(c.purgePrivate(QStringLiteral("demo")), 1);
        QVERIFY(c.get(HttpCache::makeKey(QStringLiteral("demo"), QStringLiteral("GET"), QStringLiteral("/public"), QString())));
        QVERIFY(c.get(HttpCache::makeKey(QStringLiteral("other"), QStringLiteral("GET"), QStringLiteral("/private"), QStringLiteral("s-1"))));
    }

    void sitesNeverMix()
    {
        HttpCache c(QStringLiteral(":memory:"));
        c.put(entry(QStringLiteral("a"), QStringLiteral("/x"), 10, false, QStringLiteral("Release notes")));
        c.put(entry(QStringLiteral("b"), QStringLiteral("/x"), 20, false, QStringLiteral("Release notes")));
        QCOMPARE(c.search(QStringLiteral("a"), QStringLiteral("release")).size(), 1);
        QCOMPARE(c.clearSite(QStringLiteral("a"), true), 1);
        QCOMPARE(c.siteBytes(QStringLiteral("a")), 0);
        QVERIFY(c.siteBytes(QStringLiteral("b")) > 0);
    }

    void localSearch()
    {
        HttpCache c(QStringLiteral(":memory:"));
        c.put(entry(QStringLiteral("demo"), QStringLiteral("/1"), 1, false, QStringLiteral("Release notes 6.0.15")));
        c.put(entry(QStringLiteral("demo"), QStringLiteral("/2"), 1, false, QStringLiteral("Getting started")));
        c.put(entry(QStringLiteral("demo"), QStringLiteral("/3"), 1, false, QStringLiteral("100% offline_ready")));
        QCOMPARE(c.search(QStringLiteral("demo"), QStringLiteral("notes release")).size(), 1);
        QCOMPARE(c.search(QStringLiteral("demo"), QStringLiteral("START")).size(), 1);
        QCOMPARE(c.search(QStringLiteral("demo"), QStringLiteral("%")).size(), 1); // LIKE wildcards are literal
        QCOMPARE(c.search(QStringLiteral("demo"), QStringLiteral("_")).size(), 1);
        QCOMPARE(c.search(QStringLiteral("demo"), QStringLiteral("nothing")).size(), 0);
        QCOMPARE(c.search(QStringLiteral("demo"), QString()).size(), 0);
    }

    void persistsOnDisk()
    {
        QTemporaryDir dir;
        const auto path = dir.filePath(QStringLiteral("sub/offline.sqlite"));
        const auto e = entry(QStringLiteral("demo"), QStringLiteral("/kept"), 10);
        {
            HttpCache c(path);
            c.put(e);
        }
        HttpCache again(path);
        QVERIFY(again.get(e.key));
    }

    void limitBounds()
    {
        HttpCache c(QStringLiteral(":memory:"));
        c.setLimitBytes(1);
        QCOMPARE(c.limitBytes(), 50LL * 1024 * 1024);
        c.setLimitBytes(10LL * 1024 * 1024 * 1024);
        QCOMPARE(c.limitBytes(), 2048LL * 1024 * 1024);
    }
};

QTEST_GUILESS_MAIN(HttpCacheTest)
#include "tst_httpcache.moc"
