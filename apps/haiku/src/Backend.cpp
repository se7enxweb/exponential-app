// SPDX-License-Identifier: GPL-2.0-or-later
#include "Backend.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <algorithm>
#include <exception>
#include <utility>

#include <Autolock.h>
#include <Catalog.h>
#include <Directory.h>
#include <File.h>
#include <FindDirectory.h>
#include <InterfaceDefs.h>
#include <Key.h>
#include <KeyStore.h>
#include <Mime.h>
#include <Node.h>
#include <NodeInfo.h>
#include <OS.h>
#include <Roster.h>
#include <Url.h>
#include <fs_index.h>

#include <DataIO.h>
#include <ErrorsExt.h>
#include <ExclusiveBorrow.h>
#include <HttpFields.h>
#include <HttpRequest.h>
#include <HttpResult.h>
#include <HttpSession.h>

#include <ExpClient.h>

#include "Generated.h"
#include "Loopback.h"
#include "Strings.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "Backend"

using namespace BPrivate::Network;
using expapp::Json;

namespace {

const char* kTokenSecondary = "token";
const char* kAttrName = "EXP:name";
const char* kAttrUrl = "EXP:url";
const char* kAttrSite = "EXP:site";
const char* kAttrContent = "EXP:content";
const char* kAttrLocation = "EXP:location";
const char* kAttrAdded = "EXP:added";

struct AsyncData {
	std::function<void()> work;
};

status_t
AsyncEntry(void* data)
{
	AsyncData* async = static_cast<AsyncData*>(data);
	async->work();
	delete async;
	return B_OK;
}

bool
ReadText(const BPath& path, std::string& out)
{
	BFile file(path.Path(), B_READ_ONLY);
	if (file.InitCheck() != B_OK)
		return false;
	off_t size = 0;
	if (file.GetSize(&size) != B_OK || size > 64 * 1024 * 1024)
		return false;
	out.resize((size_t)size);
	return size == 0 || file.Read(&out[0], (size_t)size) == (ssize_t)size;
}

bool
WriteText(const BPath& path, const std::string& text)
{
	BFile file(path.Path(), B_WRITE_ONLY | B_CREATE_FILE | B_ERASE_FILE);
	if (file.InitCheck() != B_OK)
		return false;
	return file.Write(text.data(), text.size()) == (ssize_t)text.size();
}

std::vector<uint8>
RandomBytes(size_t count)
{
	std::vector<uint8> bytes(count);
	FILE* random = fopen("/dev/urandom", "rb");
	if (random == NULL || fread(bytes.data(), 1, count, random) != count) {
		// The fallback is never used for secrets that leave the device without /dev/urandom on Haiku.
		srand((unsigned)system_time());
		for (uint8& b : bytes)
			b = (uint8)rand();
	}
	if (random != NULL)
		fclose(random);
	return bytes;
}

std::string
FieldValue(const BHttpFields& fields, const char* name)
{
	auto it = fields.FindField(name);
	if (it == fields.end())
		return std::string();
	std::string_view value = it->Value();
	return std::string(value.data(), value.size());
}

std::string
Sanitize(const std::string& name)
{
	std::string out;
	for (char c : name)
		out += (c == '/' || c == ':' || (unsigned char)c < 32) ? '-' : c;
	if (out.size() > 200)
		out.resize(200);
	return out.empty() ? std::string("bookmark") : out;
}

} // namespace


void
Async(const char* name, std::function<void()> work)
{
	AsyncData* data = new AsyncData{std::move(work)};
	thread_id thread = spawn_thread(AsyncEntry, name, B_NORMAL_PRIORITY, data);
	if (thread < 0) {
		data->work();
		delete data;
		return;
	}
	resume_thread(thread);
}


class Backend::LoopbackHolder {
public:
	expapp::LoopbackListener listener;
};


Backend::Backend(const expapp::AppConfig& config)
	:
	fConfig(config),
	fLock("backend"),
	fPrefs(Json::MakeObject()),
	fSession(new BHttpSession()),
	fLoopback(new LoopbackHolder())
{
	find_directory(B_USER_SETTINGS_DIRECTORY, &fSettingsDir, true);
	fSettingsDir.Append(fConfig.shortName.c_str());
	create_directory(fSettingsDir.Path(), 0700);

	BPath cacheDir;
	find_directory(B_USER_CACHE_DIRECTORY, &cacheDir, true);
	cacheDir.Append(fConfig.shortName.c_str());
	create_directory(cacheDir.Path(), 0700);
	fCache.reset(new expapp::HttpCache(cacheDir.Path()));
	fCache->Load();

	LoadSettings();
	if (fPrefs.Int("cacheLimit", 0) > 0)
		fCache->SetLimit(fPrefs.Int("cacheLimit", 0));
}

Backend::~Backend()
{
	SaveCache();
	SaveSettings();
}

int64
Backend::Now()
{
	return (int64)time(NULL);
}

void
Backend::LoadSettings()
{
	BPath path(fSettingsDir);
	path.Append("settings.json");
	std::string text;
	Json settings = ReadText(path, text) ? Json::Parse(text) : Json::MakeObject();
	for (const Json& item : settings["sites"].Items()) {
		expapp::Site site = expapp::Site::FromJson(item);
		if (!site.id.empty() && !site.baseUrl.empty())
			fUserSites.push_back(site);
	}
	for (const Json& id : settings["order"].Items())
		fOrder.push_back(id.AsString());
	fDefaultSite = settings.Str("default", fConfig.defaultSite);
	fCurrentSite = settings.Str("current", fDefaultSite);
	fPrefs = settings["prefs"].IsObject() ? settings["prefs"] : Json::MakeObject();
	// A configured site may carry per-device options (the loopback sign-in).
	for (const Json& item : settings["siteOptions"].Items()) {
		for (expapp::Site& site : fConfig.sites) {
			if (site.id == item.Str("id"))
				site.loopbackSignIn = item.Flag("loopbackSignIn", false);
		}
	}
}

void
Backend::SaveSettings()
{
	BAutolock lock(fLock);
	Json settings = Json::MakeObject();
	Json sites = Json::MakeArray();
	for (const expapp::Site& site : fUserSites)
		sites.Push(site.ToJson());
	settings.Set("sites", sites);
	Json order = Json::MakeArray();
	for (const std::string& id : fOrder)
		order.Push(Json::MakeString(id));
	settings.Set("order", order);
	settings.Set("default", Json::MakeString(fDefaultSite));
	settings.Set("current", Json::MakeString(fCurrentSite));
	settings.Set("prefs", fPrefs);
	Json options = Json::MakeArray();
	for (const expapp::Site& site : fConfig.sites) {
		Json option = Json::MakeObject();
		option.Set("id", Json::MakeString(site.id));
		option.Set("loopbackSignIn", Json::MakeBool(site.loopbackSignIn));
		options.Push(option);
	}
	settings.Set("siteOptions", options);
	BPath path(fSettingsDir);
	path.Append("settings.json");
	WriteText(path, settings.Dump());
}

// #pragma mark - Sites

std::vector<expapp::Site>
Backend::Sites()
{
	BAutolock lock(fLock);
	std::vector<expapp::Site> all = fConfig.sites;
	if (fConfig.allowUserSites)
		all.insert(all.end(), fUserSites.begin(), fUserSites.end());
	std::vector<expapp::Site> ordered;
	for (const std::string& id : fOrder) {
		for (const expapp::Site& site : all)
			if (site.id == id)
				ordered.push_back(site);
	}
	for (const expapp::Site& site : all) {
		bool listed = false;
		for (const expapp::Site& o : ordered)
			listed = listed || o.id == site.id;
		if (!listed)
			ordered.push_back(site);
	}
	return ordered;
}

bool
Backend::FindSite(const std::string& id, expapp::Site& site)
{
	for (const expapp::Site& candidate : Sites()) {
		if (candidate.id == id) {
			site = candidate;
			return true;
		}
	}
	return false;
}

expapp::Site
Backend::CurrentSite()
{
	std::vector<expapp::Site> sites = Sites();
	std::string current;
	{
		BAutolock lock(fLock);
		current = fCurrentSite;
	}
	for (const expapp::Site& site : sites)
		if (site.id == current)
			return site;
	for (const expapp::Site& site : sites)
		if (site.id == fDefaultSite)
			return site;
	return sites.empty() ? expapp::Site() : sites.front();
}

void
Backend::SetCurrentSite(const std::string& id)
{
	{
		BAutolock lock(fLock);
		fCurrentSite = id;
	}
	SaveSettings();
}

bool
Backend::AddSite(const expapp::Site& site)
{
	if (!fConfig.allowUserSites)
		return false;
	{
		BAutolock lock(fLock);
		for (const expapp::Site& existing : fUserSites)
			if (existing.id == site.id || existing.baseUrl == site.baseUrl)
				return false;
		for (const expapp::Site& existing : fConfig.sites)
			if (existing.baseUrl == site.baseUrl)
				return false;
		fUserSites.push_back(site);
	}
	SaveSettings();
	return true;
}

void
Backend::UpdateSite(const expapp::Site& site)
{
	{
		BAutolock lock(fLock);
		for (expapp::Site& existing : fUserSites)
			if (existing.id == site.id)
				existing = site;
		for (expapp::Site& existing : fConfig.sites)
			if (existing.id == site.id)
				existing.loopbackSignIn = site.loopbackSignIn;
	}
	SaveSettings();
}

void
Backend::RemoveSite(const std::string& id)
{
	SignOut(id);
	{
		BAutolock lock(fLock);
		for (auto it = fUserSites.begin(); it != fUserSites.end(); ++it) {
			if (it->id == id) {
				fUserSites.erase(it);
				break;
			}
		}
		fStates.erase(id);
	}
	fCache->PurgeSite(id);
	SaveSettings();
}

void
Backend::MoveSite(const std::string& id, int delta)
{
	std::vector<expapp::Site> sites = Sites();
	std::vector<std::string> order;
	for (const expapp::Site& site : sites)
		order.push_back(site.id);
	for (size_t i = 0; i < order.size(); i++) {
		if (order[i] != id)
			continue;
		long target = (long)i + delta;
		if (target >= 0 && target < (long)order.size())
			std::swap(order[i], order[(size_t)target]);
		break;
	}
	{
		BAutolock lock(fLock);
		fOrder = order;
	}
	SaveSettings();
}

std::string
Backend::DefaultSiteId()
{
	BAutolock lock(fLock);
	return fDefaultSite;
}

void
Backend::SetDefaultSite(const std::string& id)
{
	{
		BAutolock lock(fLock);
		fDefaultSite = id;
	}
	SaveSettings();
}

expapp::SiteCheck
Backend::CheckSite(const std::string& url, std::string& name)
{
	Exponential::Client client(url.c_str());
	client.SetTimeout(20000000);
	Exponential::Version version;
	status_t status = client.GetVersion(version);
	int32 code = client.LastStatus();
	std::string body;
	if (status == B_OK) {
		body = "{\"api\":" + std::to_string(version.api.value_or(1)) + "}";
	} else {
		BString error = client.LastError();
		int32 space = error.FindFirst(' ');
		if (code > 0 && space >= 0)
			body = error.String() + space + 1;
	}
	expapp::SiteCheck check = expapp::CheckSiteAnswer(url, code, body);
	if (check != expapp::SiteCheck::Ok)
		return check;
	Exponential::Content root;
	if (client.ResolvePath("/", root) == B_OK && root.name && root.name->Length() > 0)
		name = root.name->String();
	return check;
}

// #pragma mark - Preferences

int
Backend::TextScale()
{
	BAutolock lock(fLock);
	int scale = (int)fPrefs.Int("textScale", 100);
	return scale < 85 ? 85 : scale > 200 ? 200 : scale;
}

void
Backend::SetTextScale(int percent)
{
	{
		BAutolock lock(fLock);
		fPrefs.Set("textScale", Json::MakeNumber(percent));
	}
	SaveSettings();
}

bool
Backend::HighContrast()
{
	BAutolock lock(fLock);
	return fPrefs.Flag("highContrast", false);
}

void
Backend::SetHighContrast(bool on)
{
	{
		BAutolock lock(fLock);
		fPrefs.Set("highContrast", Json::MakeBool(on));
	}
	SaveSettings();
}

int
Backend::LastMode(const std::string& siteId)
{
	BAutolock lock(fLock);
	return (int)fPrefs["lastMode"].Int(siteId, 0);
}

void
Backend::SetLastMode(const std::string& siteId, int mode)
{
	{
		BAutolock lock(fLock);
		Json modes = fPrefs["lastMode"].IsObject() ? fPrefs["lastMode"] : Json::MakeObject();
		modes.Set(siteId, Json::MakeNumber(mode));
		fPrefs.Set("lastMode", modes);
	}
	SaveSettings();
}

std::vector<std::string>
Backend::RecentSearches()
{
	BAutolock lock(fLock);
	std::vector<std::string> recent;
	for (const Json& item : fPrefs["recentSearches"].Items())
		recent.push_back(item.AsString());
	return recent;
}

void
Backend::AddRecentSearch(const std::string& query)
{
	{
		BAutolock lock(fLock);
		Json list = Json::MakeArray();
		list.Push(Json::MakeString(query));
		for (const Json& item : fPrefs["recentSearches"].Items()) {
			if (item.AsString() != query && list.Size() < 20)
				list.Push(item);
		}
		fPrefs.Set("recentSearches", list);
	}
	SaveSettings();
}

void
Backend::ClearRecentSearches()
{
	{
		BAutolock lock(fLock);
		fPrefs.Set("recentSearches", Json::MakeArray());
	}
	SaveSettings();
}

// #pragma mark - Tokens

expapp::Tokens
Backend::LoadTokens(const std::string& siteId)
{
	{
		BAutolock lock(fLock);
		auto it = fTokens.find(siteId);
		if (it != fTokens.end())
			return it->second;
	}
	expapp::Site site;
	expapp::Tokens tokens;
	if (!FindSite(siteId, site))
		return tokens;
	BKeyStore store;
	BPasswordKey key;
	if (store.GetKey(fConfig.name.c_str(), B_KEY_TYPE_PASSWORD, site.baseUrl.c_str(), kTokenSecondary, false,
			key) == B_OK) {
		tokens = expapp::Tokens::Deserialize(key.Password());
	}
	BAutolock lock(fLock);
	fTokens[siteId] = tokens;
	return tokens;
}

void
Backend::StoreTokens(const std::string& siteId, const expapp::Tokens& tokens)
{
	expapp::Site site;
	if (!FindSite(siteId, site))
		return;
	{
		BAutolock lock(fLock);
		fTokens[siteId] = tokens;
	}
	BKeyStore store;
	store.AddKeyring(fConfig.name.c_str());
	BPasswordKey old;
	if (store.GetKey(fConfig.name.c_str(), B_KEY_TYPE_PASSWORD, site.baseUrl.c_str(), kTokenSecondary, false,
			old) == B_OK) {
		store.RemoveKey(fConfig.name.c_str(), old);
	}
	std::string secret = tokens.IsApiKey() ? tokens.accessToken : tokens.Serialize();
	BPasswordKey key(secret.c_str(), B_KEY_PURPOSE_WEB, site.baseUrl.c_str(), kTokenSecondary);
	store.AddKey(fConfig.name.c_str(), key);
}

void
Backend::DeleteTokens(const std::string& siteId)
{
	expapp::Site site;
	{
		BAutolock lock(fLock);
		fTokens[siteId] = expapp::Tokens();
	}
	if (!FindSite(siteId, site))
		return;
	BKeyStore store;
	BPasswordKey old;
	if (store.GetKey(fConfig.name.c_str(), B_KEY_TYPE_PASSWORD, site.baseUrl.c_str(), kTokenSecondary, false,
			old) == B_OK) {
		store.RemoveKey(fConfig.name.c_str(), old);
	}
}

bool
Backend::SignedIn(const std::string& siteId)
{
	return LoadTokens(siteId).Valid();
}

bool
Backend::UsesApiKey(const std::string& siteId)
{
	return LoadTokens(siteId).IsApiKey();
}

void
Backend::SetApiKey(const std::string& siteId, const std::string& key)
{
	expapp::Tokens tokens;
	tokens.accessToken = key;
	StoreTokens(siteId, tokens);
	{
		BAutolock lock(fLock);
		fStates.erase(siteId);
	}
}

void
Backend::SignOut(const std::string& siteId)
{
	DeleteTokens(siteId);
	fCache->PurgePrivate(siteId);
	BAutolock lock(fLock);
	fStates.erase(siteId);
}

std::string
Backend::Token(const std::string& siteId)
{
	expapp::Tokens tokens = LoadTokens(siteId);
	if (tokens.Valid() && !tokens.IsApiKey() && tokens.NeedsRefresh(Now()) && !tokens.refreshToken.empty()) {
		if (!Refresh(siteId))
			return std::string();
		tokens = LoadTokens(siteId);
	}
	return tokens.accessToken;
}

bool
Backend::Refresh(const std::string& siteId)
{
	expapp::Site site;
	expapp::Tokens tokens = LoadTokens(siteId);
	if (!FindSite(siteId, site) || tokens.refreshToken.empty())
		return false;
	Answer answer = Send("POST", expapp::TokenEndpoint(site.baseUrl), siteId, std::string(),
		"application/x-www-form-urlencoded", expapp::RefreshBody(site.clientId, tokens.refreshToken));
	expapp::Tokens fresh = expapp::ParseTokenAnswer(answer.body, Now());
	if (answer.status != 200 || !fresh.Valid()) {
		// A failed refresh signs the user out of that site; reading goes on anonymously (spec 6).
		if (answer.status != 0)
			SignOut(siteId);
		return false;
	}
	if (fresh.refreshToken.empty())
		fresh.refreshToken = tokens.refreshToken;
	StoreTokens(siteId, fresh);
	return true;
}

BString
Backend::SignInWithBrowser(const std::string& siteId)
{
	expapp::Site site;
	if (!FindSite(siteId, site))
		return B_TRANSLATE("Unknown site.");
	std::string error;
	expapp::LoopbackListener& listener = fLoopback->listener;
	listener.Stop();
	if (!listener.Start(fConfig.loopbackHost, fConfig.loopbackPort, &error)) {
		BString message(B_TRANSLATE("The sign-in could not listen on {address}: {error}"));
		message.ReplaceAll("{address}", fConfig.LoopbackRedirect().c_str());
		message.ReplaceAll("{error}", error.c_str());
		return message;
	}
	std::vector<uint8> random = RandomBytes(96);
	expapp::Pkce pkce = expapp::Pkce::FromRandom(random);
	std::string redirect = fConfig.LoopbackRedirect();
	std::string url = expapp::AuthorizeUrl(site.baseUrl, site.clientId, redirect, pkce);

	// The site's own login page in WebPositive (never an embedded view), or the preferred browser.
	const char* argv[] = {url.c_str(), NULL};
	status_t launched = be_roster->Launch("application/x-vnd.Haiku-WebPositive", 1, argv);
	if (launched != B_OK && launched != B_ALREADY_RUNNING) {
		BUrl browserUrl(url.c_str());
		browserUrl.OpenWithPreferredApplication(false);
	}

	std::string target = listener.WaitForCallback(5 * 60 * 1000, B_TRANSLATE("Signed in"),
		B_TRANSLATE("You can close this tab and return to the app."));
	listener.Stop();
	if (target.empty())
		return B_TRANSLATE("The sign-in was cancelled or took too long.");
	expapp::Callback callback = expapp::ParseCallback(target, pkce.state);
	if (!callback.ok) {
		if (callback.error == "state_mismatch")
			return B_TRANSLATE("The sign-in answer did not match. Nothing was changed.");
		BString message(B_TRANSLATE("The site refused the sign-in: {error}"));
		message.ReplaceAll("{error}", callback.error.c_str());
		return message;
	}
	Answer answer = Send("POST", expapp::TokenEndpoint(site.baseUrl), siteId, std::string(),
		"application/x-www-form-urlencoded",
		expapp::AuthorizationCodeBody(site.clientId, callback.code, redirect, pkce.verifier));
	expapp::Tokens tokens = expapp::ParseTokenAnswer(answer.body, Now());
	if (!tokens.Valid()) {
		BString message(B_TRANSLATE("The site refused the sign-in: {error}"));
		message.ReplaceAll("{error}", tokens.error.empty() ? "invalid_response" : tokens.error.c_str());
		return message;
	}
	StoreTokens(siteId, tokens);
	{
		BAutolock lock(fLock);
		fStates.erase(siteId);
	}
	return BString();
}

void
Backend::CancelSignIn()
{
	fLoopback->listener.Stop();
}

// #pragma mark - HTTP

std::string
Backend::ApiBase(const expapp::Site& site) const
{
	return site.baseUrl + "/api/content/v1";
}

Answer
Backend::Send(const char* method, const std::string& url, const std::string& siteId, const std::string& etag,
	const std::string& contentType, const std::string& body, bool binary)
{
	Answer answer;
	expapp::Site site;
	FindSite(siteId, site);
	try {
		BHttpRequest request{BUrl(url.c_str())};
		BHttpFields fields;
		fields.AddField("Accept", binary ? "*/*" : "application/json");
		if (!site.siteaccess.empty())
			fields.AddField("X-Siteaccess", site.siteaccess.c_str());
		if (!etag.empty())
			fields.AddField("If-None-Match", etag.c_str());
		request.SetFields(fields);
		request.SetTimeout(30000000);
		if (strcmp(method, "POST") == 0) {
			request.SetMethod(BHttpMethod::Post);
			std::unique_ptr<BMallocIO> input(new BMallocIO());
			input->Write(body.data(), body.size());
			input->Seek(0, SEEK_SET);
			request.SetRequestBody(std::move(input), BString(contentType.c_str()), (off_t)body.size());
		}
		if (binary) {
			auto buffer = make_exclusive_borrow<BMallocIO>();
			BHttpResult result = fSession->Execute(std::move(request), BBorrow<BDataIO>(buffer));
			answer.status = result.Status().code;
			result.Body();
			answer.etag = FieldValue(result.Fields(), "ETag");
			// The session gives the buffer back right after the body is complete.
			for (int i = 0; i < 500; i++) {
				try {
					answer.body.assign((const char*)buffer->Buffer(), buffer->BufferLength());
					break;
				} catch (const BBorrowError&) {
					snooze(2000);
				}
			}
		} else {
			BHttpResult result = fSession->Execute(std::move(request));
			answer.status = result.Status().code;
			const BHttpFields& headers = result.Fields();
			answer.etag = FieldValue(headers, "ETag");
			answer.retryAfter = FieldValue(headers, "Retry-After");
			answer.requestId = FieldValue(headers, "X-Request-Id");
			std::string schema = FieldValue(headers, "X-Exponential-Schema");
			if (!schema.empty() && !siteId.empty()) {
				BAutolock lock(fLock);
				fStates[siteId].servedSchemaHash = schema;
			}
			if (result.Body().text)
				answer.body.assign(result.Body().text->String(), result.Body().text->Length());
		}
	} catch (const BError& error) {
		answer.status = 0;
		answer.error = error.DebugMessage().String();
	} catch (const std::exception& error) {
		answer.status = 0;
		answer.error = error.what();
	}
	return answer;
}

Answer
Backend::Authorized(const char* method, const std::string& siteId, const std::string& url,
	const std::string& contentType, const std::string& body)
{
	// Used for writes and feature sets: the token goes in the Authorization header.
	expapp::Site site;
	FindSite(siteId, site);
	for (int attempt = 0; attempt < 2; attempt++) {
		std::string token = Token(siteId);
		Answer answer;
		try {
			BHttpRequest request{BUrl(url.c_str())};
			BHttpFields fields;
			fields.AddField("Accept", "application/json");
			if (!token.empty()) {
				std::string bearer = "Bearer " + token;
				fields.AddField("Authorization", bearer.c_str());
			}
			if (!site.siteaccess.empty())
				fields.AddField("X-Siteaccess", site.siteaccess.c_str());
			request.SetFields(fields);
			request.SetTimeout(60000000);
			if (strcmp(method, "POST") == 0) {
				request.SetMethod(BHttpMethod::Post);
				std::unique_ptr<BMallocIO> input(new BMallocIO());
				input->Write(body.data(), body.size());
				input->Seek(0, SEEK_SET);
				request.SetRequestBody(std::move(input), BString(contentType.c_str()), (off_t)body.size());
			}
			BHttpResult result = fSession->Execute(std::move(request));
			answer.status = result.Status().code;
			answer.retryAfter = FieldValue(result.Fields(), "Retry-After");
			answer.requestId = FieldValue(result.Fields(), "X-Request-Id");
			if (result.Body().text)
				answer.body.assign(result.Body().text->String(), result.Body().text->Length());
		} catch (const BError& error) {
			answer.error = error.DebugMessage().String();
		} catch (const std::exception& error) {
			answer.error = error.what();
		}
		answer.apiError = expapp::MapHttpError(answer.status, answer.body, answer.retryAfter, answer.requestId);
		if (answer.status == 401 && attempt == 0 && !token.empty() && !LoadTokens(siteId).IsApiKey()
			&& Refresh(siteId)) {
			continue;
		}
		return answer;
	}
	return Answer();
}

std::string
Backend::UserKey(const std::string& siteId)
{
	if (!SignedIn(siteId))
		return std::string();
	BAutolock lock(fLock);
	auto it = fStates.find(siteId);
	if (it != fStates.end() && !it->second.userLogin.empty())
		return it->second.userLogin;
	return "signed-in";
}

Answer
Backend::ApiGet(const std::string& siteId, const std::string& path, const std::string& query, bool allowCached)
{
	expapp::Site site;
	Answer answer;
	if (!FindSite(siteId, site))
		return answer;
	std::string key = expapp::HttpCache::Key(siteId, "GET", path, query, UserKey(siteId));
	std::string etag = fCache->ETag(key);
	std::string url = ApiBase(site) + path + (query.empty() ? "" : "?" + query);
	std::string token = Token(siteId);

	for (int attempt = 0; attempt < 2; attempt++) {
		try {
			BHttpRequest request{BUrl(url.c_str())};
			BHttpFields fields;
			fields.AddField("Accept", "application/json");
			if (!token.empty()) {
				std::string bearer = "Bearer " + token;
				fields.AddField("Authorization", bearer.c_str());
			}
			if (!site.siteaccess.empty())
				fields.AddField("X-Siteaccess", site.siteaccess.c_str());
			if (!etag.empty())
				fields.AddField("If-None-Match", etag.c_str());
			request.SetFields(fields);
			request.SetTimeout(30000000);
			BHttpResult result = fSession->Execute(std::move(request));
			answer.status = result.Status().code;
			answer.etag = FieldValue(result.Fields(), "ETag");
			answer.retryAfter = FieldValue(result.Fields(), "Retry-After");
			answer.requestId = FieldValue(result.Fields(), "X-Request-Id");
			std::string schema = FieldValue(result.Fields(), "X-Exponential-Schema");
			if (!schema.empty()) {
				BAutolock lock(fLock);
				fStates[siteId].servedSchemaHash = schema;
			}
			if (result.Body().text)
				answer.body.assign(result.Body().text->String(), result.Body().text->Length());
		} catch (const BError& error) {
			answer.status = 0;
			answer.error = error.DebugMessage().String();
		} catch (const std::exception& error) {
			answer.status = 0;
			answer.error = error.what();
		}
		if (answer.status == 401 && attempt == 0 && !token.empty() && !LoadTokens(siteId).IsApiKey()
			&& Refresh(siteId)) {
			token = Token(siteId);
			continue;
		}
		break;
	}

	int64 now = Now();
	if (answer.status == 304) {
		expapp::CacheEntry entry;
		if (fCache->Get(key, answer.body, &entry, now)) {
			fCache->Revalidated(key, now);
			answer.status = 200;
			answer.fetchedAt = now;
			return answer;
		}
	}
	if (answer.status >= 200 && answer.status < 300) {
		fCache->Put(key, siteId, answer.body, answer.etag, !token.empty(), now);
		answer.fetchedAt = now;
		return answer;
	}
	if (answer.status == 0 && allowCached) {
		expapp::CacheEntry entry;
		if (fCache->Get(key, answer.body, &entry, now)) {
			answer.status = 200;
			answer.fromCache = true;
			answer.fetchedAt = entry.fetchedAt;
			return answer;
		}
	}
	answer.apiError = expapp::MapHttpError(answer.status, answer.body, answer.retryAfter, answer.requestId);
	return answer;
}

bool
Backend::CachedApi(const std::string& siteId, const std::string& path, const std::string& query, Answer& answer)
{
	std::string key = expapp::HttpCache::Key(siteId, "GET", path, query, UserKey(siteId));
	expapp::CacheEntry entry;
	if (!fCache->Get(key, answer.body, &entry, Now()))
		return false;
	answer.status = 200;
	answer.fromCache = true;
	answer.fetchedAt = entry.fetchedAt;
	return true;
}

std::string
Backend::ImageBytes(const std::string& siteId, const std::string& url, bool* fromCache)
{
	std::string key = expapp::HttpCache::Key(siteId, "GET", url, "", "image");
	std::string body;
	expapp::CacheEntry entry;
	int64 now = Now();
	if (fCache->Get(key, body, &entry, now)) {
		if (fromCache != NULL)
			*fromCache = true;
		return body;
	}
	Answer answer = Send("GET", url, siteId, std::string(), std::string(), std::string(), true);
	if (answer.status >= 200 && answer.status < 300 && !answer.body.empty()) {
		fCache->Put(key, siteId, answer.body, answer.etag, false, now, true);
		return answer.body;
	}
	return std::string();
}

void
Backend::Describe(const std::string& siteId, const std::string& path, const std::string& query,
	const std::string& name, const std::string& text)
{
	fCache->Describe(expapp::HttpCache::Key(siteId, "GET", path, query, UserKey(siteId)), name, text);
}

bool
Backend::Pin(const std::string& siteId, const std::string& path, const std::string& query, bool pinned)
{
	return fCache->Pin(expapp::HttpCache::Key(siteId, "GET", path, query, UserKey(siteId)), pinned);
}

bool
Backend::PinImage(const std::string& siteId, const std::string& url, bool pinned)
{
	return fCache->Pin(expapp::HttpCache::Key(siteId, "GET", url, "", "image"), pinned);
}

bool
Backend::IsPinned(const std::string& siteId, const std::string& path, const std::string& query)
{
	expapp::CacheEntry entry;
	return fCache->Lookup(expapp::HttpCache::Key(siteId, "GET", path, query, UserKey(siteId)), entry)
		&& entry.pinned;
}

std::vector<expapp::CacheEntry>
Backend::PinnedEntries(const std::string& siteId)
{
	return fCache->Pinned(siteId);
}

std::vector<expapp::CacheEntry>
Backend::SearchOffline(const std::string& siteId, const std::string& query)
{
	return fCache->SearchLocal(siteId, query);
}

int64
Backend::CacheBytes()
{
	return fCache->TotalBytes();
}

int64
Backend::CacheLimit()
{
	return fCache->Limit();
}

void
Backend::SetCacheLimit(int64 bytes)
{
	fCache->SetLimit(bytes);
	{
		BAutolock lock(fLock);
		fPrefs.Set("cacheLimit", Json::MakeNumber((double)fCache->Limit()));
	}
	SaveSettings();
}

void
Backend::ClearCache()
{
	fCache->Clear();
	fCache->Save();
}

void
Backend::SaveCache()
{
	fCache->Save();
}

// #pragma mark - Writes, feature sets, discovery

Answer
Backend::GraphQL(const std::string& siteId, const std::string& operation, const Json& variables)
{
	expapp::Site site;
	if (!FindSite(siteId, site))
		return Answer();
	std::string document = expapp::GraphQLOperation(kGraphQLDocuments, operation);
	Answer answer = Authorized("POST", siteId, site.baseUrl + "/api/graphql", "application/json",
		expapp::GraphQLRequest(document, operation, variables));
	return answer;
}

Answer
Backend::FeatureGet(const std::string& siteId, const std::string& path)
{
	expapp::Site site;
	if (!FindSite(siteId, site))
		return Answer();
	return Authorized("GET", siteId, ApiBase(site) + path, std::string(), std::string());
}

Answer
Backend::FeaturePost(const std::string& siteId, const std::string& path, const Json& body)
{
	expapp::Site site;
	if (!FindSite(siteId, site))
		return Answer();
	return Authorized("POST", siteId, ApiBase(site) + path, "application/json", body.Dump());
}

Answer
Backend::UploadImage(const std::string& siteId, const BPath& file, int64 parentId, const std::string& name,
	const std::string& alt, const std::string& language)
{
	expapp::Site site;
	Answer answer;
	if (!FindSite(siteId, site))
		return answer;
	std::string bytes;
	if (!ReadText(file, bytes)) {
		answer.apiError.kind = expapp::ErrorKind::BadInput;
		return answer;
	}
	char mimeType[B_MIME_TYPE_LENGTH] = "application/octet-stream";
	BNode node(file.Path());
	BNodeInfo info(&node);
	if (info.InitCheck() != B_OK || info.GetType(mimeType) != B_OK) {
		BMimeType guessed;
		if (BMimeType::GuessMimeType(file.Path(), &guessed) == B_OK)
			strlcpy(mimeType, guessed.Type(), sizeof(mimeType));
	}
	Json variables = Json::MakeObject();
	variables.Set("parentId", Json::MakeNumber((double)parentId));
	variables.Set("name", Json::MakeString(name));
	variables.Set("alt", Json::MakeString(alt));
	if (!language.empty())
		variables.Set("language", Json::MakeString(language));
	variables.Set("publish", Json::MakeBool(true));
	std::vector<uint8> random = RandomBytes(12);
	std::string boundary = "exp-" + expapp::Base64Url(random);
	std::string document = expapp::GraphQLOperation(kGraphQLDocuments, "UploadImage");
	std::string body = expapp::MultipartUpload(boundary, document, variables, file.Leaf(), mimeType, bytes);
	return Authorized("POST", siteId, site.baseUrl + "/api/graphql", "multipart/form-data; boundary=" + boundary,
		body);
}

SiteState
Backend::State(const std::string& siteId)
{
	BAutolock lock(fLock);
	auto it = fStates.find(siteId);
	return it == fStates.end() ? SiteState() : it->second;
}

SiteState
Backend::Discover(const std::string& siteId, bool force)
{
	{
		BAutolock lock(fLock);
		auto it = fStates.find(siteId);
		if (!force && it != fStates.end() && it->second.discovered)
			return it->second;
	}
	SiteState state;
	Answer version = ApiGet(siteId, "/version", std::string());
	if (version.Ok()) {
		Json json = Json::Parse(version.body);
		state.kernel = json.Str("kernel");
		state.schemaHash = json.Str("schemaHash");
	}
	Answer operations = FeatureGet(siteId, "/operations");
	state.featureSets = expapp::ParseFeatureSets(operations.status, operations.body);

	bool signedIn = SignedIn(siteId);
	Answer session = GraphQL(siteId, "Session", Json::MakeObject());
	if (session.status == 200) {
		Json data = Json::Parse(session.body)["data"];
		const Json& user = data["currentUser"];
		state.anonymous = user.Flag("anonymous", true);
		state.userName = user.Str("name");
		state.userLogin = user.Str("login");
		const Json& siteaccess = data["siteaccess"];
		state.rootNodeId = siteaccess.Int("rootNodeId", 2);
		for (const Json& language : siteaccess["languages"].Items())
			state.languages.push_back(language.AsString());
	} else {
		state.anonymous = !signedIn;
	}
	std::string accessCheck;
	if (signedIn && state.featureSets.count("access") > 0) {
		Answer check = FeatureGet(siteId,
			"/access/check?functions=content/create,content/edit,setup/managecache,setup/system_info,user/read");
		if (check.Ok())
			accessCheck = check.body;
	}
	state.modes = expapp::ComputeModes(fConfig, signedIn, accessCheck, state.featureSets, state.anonymous);
	state.discovered = version.status != 0 || operations.status != 0;
	BAutolock lock(fLock);
	state.servedSchemaHash = fStates[siteId].servedSchemaHash;
	fStates[siteId] = state;
	return state;
}

// #pragma mark - Bookmarks

BPath
Backend::BookmarksFolder()
{
	BPath path(fSettingsDir);
	path.Append("Bookmarks");
	create_directory(path.Path(), 0700);
	return path;
}

void
Backend::InstallBookmarkType()
{
	std::string typeName = "application/x-vnd." + fConfig.bundleId + "-bookmark";
	BMimeType type(typeName.c_str());
	if (!type.IsInstalled())
		type.Install();
	type.SetShortDescription(B_TRANSLATE("Exponential bookmark"));
	type.SetPreferredApp(fConfig.Signature().c_str());
	BMessage info;
	struct Column {
		const char* name;
		const char* label;
		int32 type;
		int32 width;
	} columns[] = {
		{kAttrName, B_TRANSLATE("Name"), B_STRING_TYPE, 220},
		{kAttrSite, B_TRANSLATE("Site"), B_STRING_TYPE, 120},
		{kAttrUrl, B_TRANSLATE("Address"), B_STRING_TYPE, 260},
		{kAttrContent, B_TRANSLATE("Content ID"), B_INT64_TYPE, 80},
		{kAttrAdded, B_TRANSLATE("Added"), B_TIME_TYPE, 140},
	};
	for (const Column& column : columns) {
		info.AddString("attr:name", column.name);
		info.AddString("attr:public_name", column.label);
		info.AddInt32("attr:type", column.type);
		info.AddBool("attr:viewable", true);
		info.AddBool("attr:editable", false);
		info.AddInt32("attr:width", column.width);
		info.AddInt32("attr:alignment", B_ALIGN_LEFT);
		info.AddBool("attr:extra", false);
	}
	type.SetAttrInfo(&info);

	// Indexes make the bookmarks findable with Tracker queries (Find... by site or content id).
	BPath folder = BookmarksFolder();
	BNode node(folder.Path());
	node_ref ref;
	if (node.GetNodeRef(&ref) == B_OK) {
		fs_create_index(ref.device, kAttrSite, B_STRING_TYPE, 0);
		fs_create_index(ref.device, kAttrContent, B_INT64_TYPE, 0);
	}
}

bool
Backend::ReadBookmarkFile(const entry_ref& ref, Bookmark& bookmark)
{
	BNode node(&ref);
	if (node.InitCheck() != B_OK)
		return false;
	BString text;
	if (node.ReadAttrString(kAttrSite, &text) != B_OK)
		return false;
	bookmark.siteId = text.String();
	if (node.ReadAttrString(kAttrName, &text) == B_OK)
		bookmark.name = text.String();
	if (node.ReadAttrString(kAttrUrl, &text) == B_OK)
		bookmark.url = text.String();
	node.ReadAttr(kAttrContent, B_INT64_TYPE, 0, &bookmark.contentId, sizeof(int64));
	node.ReadAttr(kAttrLocation, B_INT64_TYPE, 0, &bookmark.locationId, sizeof(int64));
	time_t added = 0;
	node.ReadAttr(kAttrAdded, B_TIME_TYPE, 0, &added, sizeof(added));
	bookmark.addedAt = (int64)added;
	bookmark.ref = ref;
	return bookmark.contentId > 0 || bookmark.locationId > 0;
}

std::vector<Bookmark>
Backend::Bookmarks(const std::string& siteId)
{
	std::vector<Bookmark> list;
	BDirectory directory(BookmarksFolder().Path());
	entry_ref ref;
	while (directory.GetNextRef(&ref) == B_OK) {
		Bookmark bookmark;
		if (ReadBookmarkFile(ref, bookmark) && bookmark.siteId == siteId)
			list.push_back(bookmark);
	}
	std::sort(list.begin(), list.end(), [](const Bookmark& a, const Bookmark& b) {
		return a.addedAt > b.addedAt;
	});
	return list;
}

bool
Backend::IsBookmarked(const std::string& siteId, int64 contentId)
{
	for (const Bookmark& bookmark : Bookmarks(siteId))
		if (bookmark.contentId == contentId)
			return true;
	return false;
}

bool
Backend::AddBookmark(const Bookmark& bookmark)
{
	if (IsBookmarked(bookmark.siteId, bookmark.contentId))
		return true;
	BPath path = BookmarksFolder();
	std::string name = Sanitize(bookmark.name);
	BPath file(path.Path(), name.c_str());
	for (int n = 2; BEntry(file.Path()).Exists() && n < 1000; n++)
		file.SetTo(path.Path(), (name + " " + std::to_string(n)).c_str());
	BFile out(file.Path(), B_WRITE_ONLY | B_CREATE_FILE | B_ERASE_FILE);
	if (out.InitCheck() != B_OK)
		return false;
	out.Write(bookmark.url.data(), bookmark.url.size());
	BNodeInfo info(&out);
	std::string typeName = "application/x-vnd." + fConfig.bundleId + "-bookmark";
	info.SetType(typeName.c_str());
	BString value(bookmark.name.c_str());
	out.WriteAttrString(kAttrName, &value);
	value = bookmark.url.c_str();
	out.WriteAttrString(kAttrUrl, &value);
	value = bookmark.siteId.c_str();
	out.WriteAttrString(kAttrSite, &value);
	int64 content = bookmark.contentId;
	out.WriteAttr(kAttrContent, B_INT64_TYPE, 0, &content, sizeof(content));
	int64 location = bookmark.locationId;
	out.WriteAttr(kAttrLocation, B_INT64_TYPE, 0, &location, sizeof(location));
	time_t added = (time_t)(bookmark.addedAt > 0 ? bookmark.addedAt : Now());
	out.WriteAttr(kAttrAdded, B_TIME_TYPE, 0, &added, sizeof(added));
	return true;
}

bool
Backend::RemoveBookmark(const std::string& siteId, int64 contentId)
{
	bool removed = false;
	for (const Bookmark& bookmark : Bookmarks(siteId)) {
		if (bookmark.contentId != contentId)
			continue;
		BEntry entry(&bookmark.ref);
		removed = entry.Remove() == B_OK || removed;
	}
	return removed;
}

// #pragma mark - Drafts

std::vector<DraftRef>
Backend::Drafts(const std::string& siteId)
{
	BAutolock lock(fLock);
	std::vector<DraftRef> drafts;
	for (const Json& item : fPrefs["drafts"].Items()) {
		if (item.Str("siteId") != siteId)
			continue;
		DraftRef draft;
		draft.siteId = siteId;
		draft.contentId = item.Int("contentId");
		draft.version = item.Int("version");
		draft.parentId = item.Int("parentId");
		draft.language = item.Str("language");
		draft.classIdentifier = item.Str("classIdentifier");
		draft.name = item.Str("name");
		draft.key = item.Str("key");
		draft.modified = item.Int("modified");
		draft.pendingSave = item.Flag("pendingSave");
		drafts.push_back(draft);
	}
	std::sort(drafts.begin(), drafts.end(), [](const DraftRef& a, const DraftRef& b) {
		return a.modified > b.modified;
	});
	return drafts;
}

void
Backend::SaveDraft(const DraftRef& draft, const Json& form)
{
	{
		BAutolock lock(fLock);
		Json list = Json::MakeArray();
		for (const Json& item : fPrefs["drafts"].Items())
			if (item.Str("key") != draft.key)
				list.Push(item);
		Json item = Json::MakeObject();
		item.Set("siteId", Json::MakeString(draft.siteId));
		item.Set("contentId", Json::MakeNumber((double)draft.contentId));
		item.Set("version", Json::MakeNumber((double)draft.version));
		item.Set("parentId", Json::MakeNumber((double)draft.parentId));
		item.Set("language", Json::MakeString(draft.language));
		item.Set("classIdentifier", Json::MakeString(draft.classIdentifier));
		item.Set("name", Json::MakeString(draft.name));
		item.Set("key", Json::MakeString(draft.key));
		item.Set("modified", Json::MakeNumber((double)Now()));
		item.Set("pendingSave", Json::MakeBool(draft.pendingSave));
		list.Push(item);
		fPrefs.Set("drafts", list);
	}
	BPath folder(fSettingsDir);
	folder.Append("Drafts");
	create_directory(folder.Path(), 0700);
	BPath file(folder.Path(), (draft.key + ".json").c_str());
	WriteText(file, form.Dump());
	SaveSettings();
}

bool
Backend::LoadDraftForm(const std::string& key, Json& form)
{
	BPath file(fSettingsDir);
	file.Append("Drafts");
	file.Append((key + ".json").c_str());
	std::string text;
	if (!ReadText(file, text))
		return false;
	form = Json::Parse(text);
	return form.IsObject();
}

void
Backend::RemoveDraft(const std::string& key)
{
	{
		BAutolock lock(fLock);
		Json list = Json::MakeArray();
		for (const Json& item : fPrefs["drafts"].Items())
			if (item.Str("key") != key)
				list.Push(item);
		fPrefs.Set("drafts", list);
	}
	BPath file(fSettingsDir);
	file.Append("Drafts");
	file.Append((key + ".json").c_str());
	BEntry(file.Path()).Remove();
	SaveSettings();
}

std::string
Backend::NewRemoteId()
{
	return expapp::RemoteIdFrom(RandomBytes(16));
}
