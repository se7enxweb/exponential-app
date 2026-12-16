// SPDX-License-Identifier: GPL-2.0-or-later
// The offline cache (docs/spec.md, section 8): every answer of the core REST API with its ETag, keyed by site,
// method, path, query and user; stale-while-revalidate; LRU eviction of unpinned entries above the limit; pinned
// entries are never evicted; signing out deletes the site's private entries.

namespace Exp {

    public class CacheEntry : Object {
        public string key;
        public string body;
        public string? etag;
        public int64 fetched_at;   // unix seconds
        public bool pinned;
        public bool private_;
        public string? name;

        public int64 age (int64 now = 0) {
            return (now != 0 ? now : get_real_time () / 1000000) - fetched_at;
        }
    }

    public class Cache : Object {
        Sqlite.Database db;
        public int64 limit_bytes { get; set; default = 200 * 1024 * 1024; }
        /** The clock, replaceable by tests (unix seconds). */
        public delegate int64 Clock ();
        Clock clock = () => get_real_time () / 1000000;

        public Cache (string path) throws Error {
            if (path != ":memory:") DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            if (Sqlite.Database.open_v2 (path, out db, Sqlite.OPEN_READWRITE | Sqlite.OPEN_CREATE) != Sqlite.OK)
                throw new IOError.FAILED ("cannot open the cache %s", path);
            exec ("PRAGMA journal_mode=WAL");
            exec ("""CREATE TABLE IF NOT EXISTS entry (
                key TEXT PRIMARY KEY, site TEXT NOT NULL, user TEXT NOT NULL, body TEXT NOT NULL, etag TEXT,
                fetched_at INTEGER NOT NULL, used_at INTEGER NOT NULL, bytes INTEGER NOT NULL,
                pinned INTEGER NOT NULL DEFAULT 0, private INTEGER NOT NULL DEFAULT 0, name TEXT, text TEXT)""");
            exec ("CREATE INDEX IF NOT EXISTS entry_lru ON entry (pinned, used_at)");
            exec ("CREATE INDEX IF NOT EXISTS entry_site ON entry (site, user)");
        }

        public void set_clock (owned Clock c) {
            clock = (owned) c;
        }

        void exec (string sql) throws Error {
            string err;
            if (db.exec (sql, null, out err) != Sqlite.OK) throw new IOError.FAILED ("cache: %s", err);
        }

        Sqlite.Statement prepare (string sql) throws Error {
            Sqlite.Statement st;
            if (db.prepare_v2 (sql, -1, out st) != Sqlite.OK) throw new IOError.FAILED ("cache: %s", db.errmsg ());
            return st;
        }

        /** site + method + path + query + user (spec 8). The user is "anon" for anonymous requests. */
        public static string key (string site, string method, string path_and_query, string? user) {
            return "%s %s %s %s".printf (site, method.up (), path_and_query, user ?? "anon");
        }

        public CacheEntry? get (string key) throws Error {
            var st = prepare ("SELECT body, etag, fetched_at, pinned, private, name FROM entry WHERE key = ?");
            st.bind_text (1, key);
            if (st.step () != Sqlite.ROW) return null;
            var e = new CacheEntry ();
            e.key = key;
            e.body = st.column_text (0);
            e.etag = st.column_text (1);
            e.fetched_at = st.column_int64 (2);
            e.pinned = st.column_int (3) != 0;
            e.private_ = st.column_int (4) != 0;
            e.name = st.column_text (5);
            var touch = prepare ("UPDATE entry SET used_at = ? WHERE key = ?");
            touch.bind_int64 (1, clock ());
            touch.bind_text (2, key);
            touch.step ();
            return e;
        }

        /**
         * Stores an answer. name and text are what the local search finds (a content's name and plain text).
         * A pinned entry stays pinned when it is refreshed.
         */
        public void put (string key, string site, string? user, string body, string? etag, string? name = null, string? text = null) throws Error {
            var st = prepare ("""INSERT INTO entry (key, site, user, body, etag, fetched_at, used_at, bytes, private, name, text)
                VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6, ?7, ?8, ?9, ?10)
                ON CONFLICT(key) DO UPDATE SET body = ?4, etag = ?5, fetched_at = ?6, used_at = ?6, bytes = ?7,
                name = coalesce(?9, name), text = coalesce(?10, text)""");
            st.bind_text (1, key);
            st.bind_text (2, site);
            st.bind_text (3, user ?? "anon");
            st.bind_text (4, body);
            if (etag != null) st.bind_text (5, etag); else st.bind_null (5);
            st.bind_int64 (6, clock ());
            st.bind_int64 (7, body.length + key.length);
            st.bind_int (8, user != null ? 1 : 0);
            if (name != null) st.bind_text (9, name); else st.bind_null (9);
            if (text != null) st.bind_text (10, text); else st.bind_null (10);
            if (st.step () != Sqlite.DONE) throw new IOError.FAILED ("cache: %s", db.errmsg ());
            evict ();
        }

        /** A 304 answer: the stored body is current again. */
        public void revalidated (string key) throws Error {
            var st = prepare ("UPDATE entry SET fetched_at = ?1, used_at = ?1 WHERE key = ?2");
            st.bind_int64 (1, clock ());
            st.bind_text (2, key);
            st.step ();
        }

        public void pin (string key, bool pinned) throws Error {
            var st = prepare ("UPDATE entry SET pinned = ? WHERE key = ?");
            st.bind_int (1, pinned ? 1 : 0);
            st.bind_text (2, key);
            st.step ();
        }

        public int64 total_bytes () throws Error {
            var st = prepare ("SELECT coalesce(sum(bytes), 0) FROM entry");
            st.step ();
            return st.column_int64 (0);
        }

        public int64 pinned_bytes (string? site = null) throws Error {
            var st = prepare ("SELECT coalesce(sum(bytes), 0) FROM entry WHERE pinned = 1 AND (?1 IS NULL OR site = ?1)");
            if (site != null) st.bind_text (1, site); else st.bind_null (1);
            st.step ();
            return st.column_int64 (0);
        }

        /** Removes the least recently used unpinned entries until the total is within the limit. */
        public void evict () throws Error {
            var total = total_bytes ();
            if (total <= limit_bytes) return;
            var st = prepare ("SELECT key, bytes FROM entry WHERE pinned = 0 ORDER BY used_at ASC, rowid ASC");
            string[] victims = {};
            while (total > limit_bytes && st.step () == Sqlite.ROW) {
                victims += st.column_text (0);
                total -= st.column_int64 (1);
            }
            var del = prepare ("DELETE FROM entry WHERE key = ?");
            foreach (var k in victims) {
                del.reset ();
                del.bind_text (1, k);
                del.step ();
            }
        }

        /** Signing out: everything fetched with the user's token for the site goes (spec 8). */
        public void forget_private (string site) throws Error {
            var st = prepare ("DELETE FROM entry WHERE site = ? AND private = 1");
            st.bind_text (1, site);
            st.step ();
        }

        /** Everything of a site (the site was removed). */
        public void forget_site (string site) throws Error {
            var st = prepare ("DELETE FROM entry WHERE site = ?");
            st.bind_text (1, site);
            st.step ();
        }

        /** Unpinned entries only ("Clear offline storage" keeps what the user pinned). */
        public void clear_unpinned () throws Error {
            exec ("DELETE FROM entry WHERE pinned = 0");
        }

        public void clear_all () throws Error {
            exec ("DELETE FROM entry");
        }

        /** The pinned entries of a site, newest first. */
        public GenericArray<CacheEntry> pinned (string site) throws Error {
            var list = new GenericArray<CacheEntry> ();
            var st = prepare ("SELECT key, body, etag, fetched_at, name FROM entry WHERE site = ? AND pinned = 1 ORDER BY fetched_at DESC");
            st.bind_text (1, site);
            while (st.step () == Sqlite.ROW) {
                var e = new CacheEntry ();
                e.key = st.column_text (0);
                e.body = st.column_text (1);
                e.etag = st.column_text (2);
                e.fetched_at = st.column_int64 (3);
                e.name = st.column_text (4);
                e.pinned = true;
                list.add (e);
            }
            return list;
        }

        /** Local search over cached names and text (spec 8, offline search). Bodies of matching content answers. */
        public GenericArray<string> search (string site, string? user, string words, int limit = 50) throws Error {
            var list = new GenericArray<string> ();
            var st = prepare ("""SELECT body FROM entry WHERE site = ?1 AND (user = ?2 OR user = 'anon') AND name IS NOT NULL
                AND (name LIKE ?3 ESCAPE '\' OR text LIKE ?3 ESCAPE '\') ORDER BY used_at DESC LIMIT ?4""");
            st.bind_text (1, site);
            st.bind_text (2, user ?? "anon");
            st.bind_text (3, "%" + words.strip ().replace ("\\", "\\\\").replace ("%", "\\%").replace ("_", "\\_") + "%");
            st.bind_int (4, limit);
            while (st.step () == Sqlite.ROW) list.add (st.column_text (0));
            return list;
        }
    }
}
