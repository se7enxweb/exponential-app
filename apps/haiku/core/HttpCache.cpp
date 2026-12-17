// SPDX-License-Identifier: GPL-2.0-or-later
#include "HttpCache.h"

#include <algorithm>
#include <cctype>
#include <cstdio>

#include "Auth.h"
#include "JsonValue.h"

namespace expapp {

namespace {

bool
ReadFile(const std::string& path, std::string& out)
{
	FILE* file = fopen(path.c_str(), "rb");
	if (file == nullptr)
		return false;
	out.clear();
	char buffer[16384];
	size_t read;
	while ((read = fread(buffer, 1, sizeof(buffer), file)) > 0)
		out.append(buffer, read);
	fclose(file);
	return true;
}

bool
WriteFile(const std::string& path, const std::string& data)
{
	std::string temporary = path + ".part";
	FILE* file = fopen(temporary.c_str(), "wb");
	if (file == nullptr)
		return false;
	bool ok = fwrite(data.data(), 1, data.size(), file) == data.size();
	ok = fclose(file) == 0 && ok;
	if (!ok) {
		remove(temporary.c_str());
		return false;
	}
	return rename(temporary.c_str(), path.c_str()) == 0;
}

std::string
Hex(const std::vector<uint8_t>& bytes, size_t count)
{
	static const char* kHex = "0123456789abcdef";
	std::string out;
	for (size_t i = 0; i < count && i < bytes.size(); i++) {
		out += kHex[bytes[i] >> 4];
		out += kHex[bytes[i] & 15];
	}
	return out;
}

} // namespace

std::string
Lowercase(const std::string& text)
{
	std::string out = text;
	for (char& c : out)
		c = (char)tolower((unsigned char)c);
	return out;
}

HttpCache::HttpCache(const std::string& directory, int64_t limit)
	:
	fDirectory(directory),
	fLimit(limit)
{
}

std::string
HttpCache::Key(const std::string& site, const std::string& method, const std::string& path, const std::string& query,
	const std::string& user)
{
	return site + " " + method + " " + path + (query.empty() ? "" : "?" + query) + " " + user;
}

std::string
HttpCache::PathOf(const std::string& file) const
{
	return fDirectory + "/" + file;
}

bool
HttpCache::Load()
{
	std::lock_guard<std::mutex> lock(fLock);
	std::string text;
	if (!ReadFile(PathOf("index.json"), text))
		return false;
	Json index = Json::Parse(text);
	if (index.Int("limit", 0) >= kMinimumLimit)
		fLimit = std::min(index.Int("limit", 0), kMaximumLimit);
	fEntries.clear();
	for (const Json& item : index["entries"].Items()) {
		CacheEntry entry;
		entry.key = item.Str("key");
		entry.site = item.Str("site");
		entry.etag = item.Str("etag");
		entry.file = item.Str("file");
		entry.bytes = item.Int("bytes");
		entry.fetchedAt = item.Int("fetchedAt");
		entry.lastUsed = item.Int("lastUsed");
		entry.pinned = item.Flag("pinned");
		entry.isPrivate = item.Flag("private");
		entry.image = item.Flag("image");
		entry.name = item.Str("name");
		entry.text = item.Str("text");
		if (!entry.key.empty() && !entry.file.empty())
			fEntries[entry.key] = entry;
	}
	return true;
}

bool
HttpCache::Save()
{
	std::lock_guard<std::mutex> lock(fLock);
	Json index = Json::MakeObject();
	index.Set("limit", Json::MakeNumber((double)fLimit));
	Json entries = Json::MakeArray();
	for (const auto& pair : fEntries) {
		const CacheEntry& entry = pair.second;
		Json item = Json::MakeObject();
		item.Set("key", Json::MakeString(entry.key));
		item.Set("site", Json::MakeString(entry.site));
		item.Set("etag", Json::MakeString(entry.etag));
		item.Set("file", Json::MakeString(entry.file));
		item.Set("bytes", Json::MakeNumber((double)entry.bytes));
		item.Set("fetchedAt", Json::MakeNumber((double)entry.fetchedAt));
		item.Set("lastUsed", Json::MakeNumber((double)entry.lastUsed));
		item.Set("pinned", Json::MakeBool(entry.pinned));
		item.Set("private", Json::MakeBool(entry.isPrivate));
		item.Set("image", Json::MakeBool(entry.image));
		item.Set("name", Json::MakeString(entry.name));
		item.Set("text", Json::MakeString(entry.text.substr(0, 4000)));
		entries.Push(item);
	}
	index.Set("entries", entries);
	return WriteFile(PathOf("index.json"), index.Dump());
}

bool
HttpCache::Get(const std::string& key, std::string& body, CacheEntry* entry, int64_t now)
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	if (it == fEntries.end())
		return false;
	if (!ReadFile(PathOf(it->second.file), body)) {
		RemoveLocked(it);
		return false;
	}
	it->second.lastUsed = now;
	if (entry != nullptr)
		*entry = it->second;
	return true;
}

bool
HttpCache::Lookup(const std::string& key, CacheEntry& entry) const
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	if (it == fEntries.end())
		return false;
	entry = it->second;
	return true;
}

std::string
HttpCache::ETag(const std::string& key) const
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	return it == fEntries.end() ? std::string() : it->second.etag;
}

void
HttpCache::Put(const std::string& key, const std::string& site, const std::string& body, const std::string& etag,
	bool isPrivate, int64_t now, bool image)
{
	std::lock_guard<std::mutex> lock(fLock);
	CacheEntry& entry = fEntries[key];
	bool pinned = entry.pinned;
	std::string name = entry.name;
	std::string text = entry.text;
	entry.key = key;
	entry.site = site;
	entry.etag = etag;
	entry.file = Hex(Sha256(key), 16);
	entry.bytes = (int64_t)body.size();
	entry.fetchedAt = now;
	entry.lastUsed = now;
	entry.pinned = pinned;
	entry.isPrivate = isPrivate;
	entry.image = image;
	entry.name = name;
	entry.text = text;
	if (!WriteFile(PathOf(entry.file), body)) {
		fEntries.erase(key);
		return;
	}
	EvictLocked();
}

void
HttpCache::Revalidated(const std::string& key, int64_t now)
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	if (it != fEntries.end()) {
		it->second.fetchedAt = now;
		it->second.lastUsed = now;
	}
}

void
HttpCache::Describe(const std::string& key, const std::string& name, const std::string& text)
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	if (it != fEntries.end()) {
		it->second.name = name;
		it->second.text = text;
	}
}

bool
HttpCache::Pin(const std::string& key, bool pinned)
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	if (it == fEntries.end())
		return false;
	it->second.pinned = pinned;
	if (!pinned)
		EvictLocked();
	return true;
}

bool
HttpCache::Remove(const std::string& key)
{
	std::lock_guard<std::mutex> lock(fLock);
	auto it = fEntries.find(key);
	if (it == fEntries.end())
		return false;
	RemoveLocked(it);
	return true;
}

void
HttpCache::RemoveLocked(std::map<std::string, CacheEntry>::iterator it)
{
	remove(PathOf(it->second.file).c_str());
	fEntries.erase(it);
}

void
HttpCache::PurgePrivate(const std::string& site)
{
	std::lock_guard<std::mutex> lock(fLock);
	for (auto it = fEntries.begin(); it != fEntries.end();) {
		auto next = std::next(it);
		if (it->second.site == site && it->second.isPrivate)
			RemoveLocked(it);
		it = next;
	}
}

void
HttpCache::PurgeSite(const std::string& site)
{
	std::lock_guard<std::mutex> lock(fLock);
	for (auto it = fEntries.begin(); it != fEntries.end();) {
		auto next = std::next(it);
		if (it->second.site == site)
			RemoveLocked(it);
		it = next;
	}
}

void
HttpCache::Clear()
{
	std::lock_guard<std::mutex> lock(fLock);
	for (auto it = fEntries.begin(); it != fEntries.end();) {
		auto next = std::next(it);
		RemoveLocked(it);
		it = next;
	}
}

void
HttpCache::SetLimit(int64_t limit)
{
	std::lock_guard<std::mutex> lock(fLock);
	fLimit = std::max(kMinimumLimit, std::min(limit, kMaximumLimit));
	EvictLocked();
}

int64_t
HttpCache::TotalBytes() const
{
	std::lock_guard<std::mutex> lock(fLock);
	int64_t total = 0;
	for (const auto& pair : fEntries)
		total += pair.second.bytes;
	return total;
}

int64_t
HttpCache::Evict()
{
	std::lock_guard<std::mutex> lock(fLock);
	return EvictLocked();
}

int64_t
HttpCache::EvictLocked()
{
	int64_t total = 0;
	std::vector<std::pair<int64_t, std::string>> candidates;
	for (const auto& pair : fEntries) {
		total += pair.second.bytes;
		if (!pair.second.pinned)
			candidates.emplace_back(pair.second.lastUsed, pair.first);
	}
	std::sort(candidates.begin(), candidates.end());
	int64_t freed = 0;
	for (const auto& candidate : candidates) {
		if (total <= fLimit)
			break;
		auto it = fEntries.find(candidate.second);
		if (it == fEntries.end())
			continue;
		total -= it->second.bytes;
		freed += it->second.bytes;
		RemoveLocked(it);
	}
	return freed;
}

std::vector<CacheEntry>
HttpCache::Pinned(const std::string& site) const
{
	std::lock_guard<std::mutex> lock(fLock);
	std::vector<CacheEntry> result;
	for (const auto& pair : fEntries)
		if (pair.second.pinned && pair.second.site == site && !pair.second.image)
			result.push_back(pair.second);
	return result;
}

std::vector<CacheEntry>
HttpCache::SearchLocal(const std::string& site, const std::string& query) const
{
	std::vector<std::string> words;
	std::string word;
	for (char c : Lowercase(query) + " ") {
		if (isspace((unsigned char)c)) {
			if (!word.empty())
				words.push_back(word);
			word.clear();
		} else {
			word += c;
		}
	}
	std::lock_guard<std::mutex> lock(fLock);
	std::vector<CacheEntry> result;
	if (words.empty())
		return result;
	for (const auto& pair : fEntries) {
		const CacheEntry& entry = pair.second;
		if (entry.site != site || entry.image || entry.name.empty())
			continue;
		std::string haystack = Lowercase(entry.name + "\n" + entry.text);
		bool all = true;
		for (const std::string& w : words)
			all = all && haystack.find(w) != std::string::npos;
		if (all)
			result.push_back(entry);
	}
	std::sort(result.begin(), result.end(), [](const CacheEntry& a, const CacheEntry& b) {
		return a.name < b.name;
	});
	return result;
}

} // namespace expapp
