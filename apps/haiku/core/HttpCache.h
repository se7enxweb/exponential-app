// SPDX-License-Identifier: GPL-2.0-or-later
// The offline store of spec 8: every answer read with its ETag (If-None-Match -> 304 reuses it), shown at once
// and refreshed (stale-while-revalidate), least recently used entries evicted above the limit, pinned entries
// ("Save offline") never evicted, and everything read with a token purged on sign-out.
#ifndef EXP_CORE_HTTPCACHE_H
#define EXP_CORE_HTTPCACHE_H

#include <cstdint>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace expapp {

struct CacheEntry {
	std::string key;
	std::string site;
	std::string etag;
	std::string file;
	int64_t bytes = 0;
	int64_t fetchedAt = 0;
	int64_t lastUsed = 0;
	bool pinned = false;
	bool isPrivate = false;	// read with a token: deleted on sign-out
	bool image = false;
	std::string name;		// for the offline search and the Saved list
	std::string text;
};

class HttpCache {
public:
	static constexpr int64_t kDefaultLimit = 200LL * 1024 * 1024;
	static constexpr int64_t kMinimumLimit = 50LL * 1024 * 1024;
	static constexpr int64_t kMaximumLimit = 2048LL * 1024 * 1024;
	static constexpr int64_t kStaleAfter = 300;	// seconds: the "Updated ..." stamp shows from here on

	explicit HttpCache(const std::string& directory, int64_t limit = kDefaultLimit);

	// site + method + path + query + user (spec 8).
	static std::string Key(const std::string& site, const std::string& method, const std::string& path,
		const std::string& query, const std::string& user);

	bool Load();
	bool Save();

	bool Get(const std::string& key, std::string& body, CacheEntry* entry, int64_t now);
	bool Lookup(const std::string& key, CacheEntry& entry) const;
	std::string ETag(const std::string& key) const;
	void Put(const std::string& key, const std::string& site, const std::string& body, const std::string& etag,
		bool isPrivate, int64_t now, bool image = false);
	void Revalidated(const std::string& key, int64_t now);	// a 304
	void Describe(const std::string& key, const std::string& name, const std::string& text);
	bool Pin(const std::string& key, bool pinned);
	bool Remove(const std::string& key);

	void PurgePrivate(const std::string& site);
	void PurgeSite(const std::string& site);
	void Clear();

	void SetLimit(int64_t limit);
	int64_t Limit() const { return fLimit; }
	int64_t TotalBytes() const;
	int64_t Evict();	// returns the bytes freed

	std::vector<CacheEntry> Pinned(const std::string& site) const;
	// Names and text of the stored items of a site that contain every word of the query (case-insensitive).
	std::vector<CacheEntry> SearchLocal(const std::string& site, const std::string& query) const;

	static bool IsStale(const CacheEntry& entry, int64_t now) { return now - entry.fetchedAt > kStaleAfter; }

private:
	std::string PathOf(const std::string& file) const;
	void RemoveLocked(std::map<std::string, CacheEntry>::iterator it);
	int64_t EvictLocked();

	std::string fDirectory;
	int64_t fLimit;
	std::map<std::string, CacheEntry> fEntries;
	mutable std::mutex fLock;
};

std::string Lowercase(const std::string& text);

} // namespace expapp

#endif
