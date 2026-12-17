// SPDX-License-Identifier: GPL-2.0-or-later
// Everything the windows ask the sites for, and what the app keeps on disk: the sites list, preferences, tokens
// (Haiku's key store), bookmarks (files with attributes Tracker shows) and the offline store. Every network method
// blocks: call it from a thread of its own (Async()), never from a window's message loop.
#ifndef EXP_BACKEND_H
#define EXP_BACKEND_H

#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>

#include <Entry.h>
#include <Locker.h>
#include <Messenger.h>
#include <Path.h>
#include <String.h>

#include "AppModel.h"
#include "Auth.h"
#include "Config.h"
#include "HttpCache.h"
#include "JsonValue.h"
#include "Routes.h"

namespace BPrivate { namespace Network { class BHttpSession; } }

// Runs work in a thread of its own.
void Async(const char* name, std::function<void()> work);

struct Answer {
	int status = 0;
	std::string body;
	std::string etag;
	std::string retryAfter;
	std::string requestId;
	std::string error;		// transport error (no answer)
	bool fromCache = false;	// the network did not answer: this is the stored copy
	int64 fetchedAt = 0;
	expapp::ApiError apiError;

	bool Ok() const { return status >= 200 && status < 300 && apiError.kind == expapp::ErrorKind::None; }
};

struct SiteState {
	bool discovered = false;
	std::set<std::string> featureSets;
	expapp::Modes modes;
	std::string userName;
	std::string userLogin;
	bool anonymous = true;
	int64 rootNodeId = 2;
	std::vector<std::string> languages;
	std::string kernel;
	std::string schemaHash;
	std::string servedSchemaHash;
};

struct Bookmark {
	std::string siteId;
	int64 contentId = 0;
	int64 locationId = 0;
	std::string name;
	std::string url;
	int64 addedAt = 0;
	entry_ref ref;
};

struct DraftRef {
	std::string siteId;
	int64 contentId = 0;	// 0: not on the site yet
	int64 version = 0;
	int64 parentId = 0;
	std::string language;
	std::string classIdentifier;
	std::string name;
	std::string key;		// local id of the autosave file
	int64 modified = 0;
	bool pendingSave = false;	// saved while offline, sent when the site answers again
};

class Backend {
public:
	Backend(const expapp::AppConfig& config);
	~Backend();

	const expapp::AppConfig& Config() const { return fConfig; }

	// Sites (spec 7)
	std::vector<expapp::Site> Sites();
	expapp::Site CurrentSite();
	bool FindSite(const std::string& id, expapp::Site& site);
	void SetCurrentSite(const std::string& id);
	bool AddSite(const expapp::Site& site);
	void RemoveSite(const std::string& id);
	void MoveSite(const std::string& id, int delta);
	void SetDefaultSite(const std::string& id);
	std::string DefaultSiteId();
	void UpdateSite(const expapp::Site& site);
	// GET {url}/api/content/v1/version through the generated client.
	expapp::SiteCheck CheckSite(const std::string& url, std::string& name);

	// Preferences
	int TextScale();			// percent, 85-200
	void SetTextScale(int percent);
	bool HighContrast();
	void SetHighContrast(bool on);
	int LastMode(const std::string& siteId);
	void SetLastMode(const std::string& siteId, int mode);
	std::vector<std::string> RecentSearches();
	void AddRecentSearch(const std::string& query);
	void ClearRecentSearches();

	// Sign-in (spec 6)
	bool SignedIn(const std::string& siteId);
	bool UsesApiKey(const std::string& siteId);
	void SetApiKey(const std::string& siteId, const std::string& key);
	void SignOut(const std::string& siteId);
	// Opens WebPositive on the site's login and waits for the loopback redirect; returns an empty string or a
	// translated error.
	BString SignInWithBrowser(const std::string& siteId);
	void CancelSignIn();

	// Capability discovery (spec 15)
	SiteState Discover(const std::string& siteId, bool force = false);
	SiteState State(const std::string& siteId);

	// Reads of the content API with the offline store (spec 8)
	Answer ApiGet(const std::string& siteId, const std::string& path, const std::string& query,
		bool allowCached = true);
	bool CachedApi(const std::string& siteId, const std::string& path, const std::string& query, Answer& answer);
	std::string ImageBytes(const std::string& siteId, const std::string& url, bool* fromCache = nullptr);
	void Describe(const std::string& siteId, const std::string& path, const std::string& query,
		const std::string& name, const std::string& text);
	bool Pin(const std::string& siteId, const std::string& path, const std::string& query, bool pinned);
	bool IsPinned(const std::string& siteId, const std::string& path, const std::string& query);
	bool PinImage(const std::string& siteId, const std::string& url, bool pinned);
	std::vector<expapp::CacheEntry> PinnedEntries(const std::string& siteId);
	std::vector<expapp::CacheEntry> SearchOffline(const std::string& siteId, const std::string& query);
	int64 CacheBytes();
	int64 CacheLimit();
	void SetCacheLimit(int64 bytes);
	void ClearCache();
	void SaveCache();

	// Writes and admin data
	Answer GraphQL(const std::string& siteId, const std::string& operation, const expapp::Json& variables);
	Answer FeatureGet(const std::string& siteId, const std::string& path);	// below /api/content/v1
	Answer FeaturePost(const std::string& siteId, const std::string& path, const expapp::Json& body);
	Answer UploadImage(const std::string& siteId, const BPath& file, int64 parentId, const std::string& name,
		const std::string& alt, const std::string& language);

	// Bookmarks (R5): files in the settings folder with attributes Tracker shows and queries.
	std::vector<Bookmark> Bookmarks(const std::string& siteId);
	bool IsBookmarked(const std::string& siteId, int64 contentId);
	bool AddBookmark(const Bookmark& bookmark);
	bool RemoveBookmark(const std::string& siteId, int64 contentId);
	static bool ReadBookmarkFile(const entry_ref& ref, Bookmark& bookmark);
	BPath BookmarksFolder();
	void InstallBookmarkType();

	// Drafts (E1) and the editor's autosave
	std::vector<DraftRef> Drafts(const std::string& siteId);
	void SaveDraft(const DraftRef& draft, const expapp::Json& form);
	bool LoadDraftForm(const std::string& key, expapp::Json& form);
	void RemoveDraft(const std::string& key);

	std::string NewRemoteId();
	static int64 Now();

private:
	std::string Token(const std::string& siteId);
	bool Refresh(const std::string& siteId);
	expapp::Tokens LoadTokens(const std::string& siteId);
	void StoreTokens(const std::string& siteId, const expapp::Tokens& tokens);
	void DeleteTokens(const std::string& siteId);
	Answer Send(const char* method, const std::string& url, const std::string& siteId, const std::string& etag,
		const std::string& contentType, const std::string& body, bool binary = false);
	Answer Authorized(const char* method, const std::string& siteId, const std::string& url,
		const std::string& contentType, const std::string& body);
	void LoadSettings();
	void SaveSettings();
	std::string ApiBase(const expapp::Site& site) const;
	std::string UserKey(const std::string& siteId);

	expapp::AppConfig fConfig;
	BLocker fLock;
	BPath fSettingsDir;
	std::vector<expapp::Site> fUserSites;
	std::vector<std::string> fOrder;
	std::string fDefaultSite;
	std::string fCurrentSite;
	expapp::Json fPrefs;
	std::map<std::string, expapp::Tokens> fTokens;
	std::map<std::string, SiteState> fStates;
	std::unique_ptr<expapp::HttpCache> fCache;
	std::unique_ptr<BPrivate::Network::BHttpSession> fSession;
	class LoopbackHolder;
	std::unique_ptr<LoopbackHolder> fLoopback;
};

#endif
