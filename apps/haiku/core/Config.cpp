// SPDX-License-Identifier: GPL-2.0-or-later
#include "Config.h"

#include <initializer_list>

namespace expapp {

namespace {

void
Known(const Json& object, const char* group, std::initializer_list<const char*> keys,
	std::vector<std::string>* warnings)
{
	if (warnings == nullptr || !object.IsObject())
		return;
	for (const auto& member : object.Members()) {
		bool known = false;
		for (const char* key : keys)
			known = known || member.first == key;
		if (!known)
			warnings->push_back(std::string("unknown key ") + group + member.first);
	}
}

void
Text(const Json& object, const char* key, std::string& target)
{
	const Json& value = object.Get(key);
	if (value.IsString() && !value.AsString().empty())
		target = value.AsString();
}

void
Flag(const Json& object, const char* key, bool& target)
{
	const Json& value = object.Get(key);
	if (value.IsBool())
		target = value.AsBool();
}

} // namespace

Json
Site::ToJson() const
{
	Json json = Json::MakeObject();
	json.Set("id", Json::MakeString(id));
	json.Set("name", Json::MakeString(name));
	json.Set("baseUrl", Json::MakeString(baseUrl));
	json.Set("siteaccess", siteaccess.empty() ? Json() : Json::MakeString(siteaccess));
	Json oauth = Json::MakeObject();
	oauth.Set("clientId", Json::MakeString(clientId));
	json.Set("oauth", oauth);
	json.Set("loopbackSignIn", Json::MakeBool(loopbackSignIn));
	return json;
}

Site
Site::FromJson(const Json& json)
{
	Site site;
	site.id = json.Str("id");
	site.name = json.Str("name");
	site.baseUrl = json.Str("baseUrl");
	while (!site.baseUrl.empty() && site.baseUrl.back() == '/')
		site.baseUrl.pop_back();
	site.siteaccess = json.Str("siteaccess");
	std::string clientId = json.Get("oauth").Str("clientId");
	if (!clientId.empty())
		site.clientId = clientId;
	site.loopbackSignIn = json.Flag("loopbackSignIn", false);
	if (site.name.empty())
		site.name = site.baseUrl;
	return site;
}

std::string
AppConfig::Signature() const
{
	if (!haikuSignature.empty())
		return haikuSignature;
	return "application/x-vnd." + bundleId + ".haiku";
}

std::string
AppConfig::LoopbackRedirect() const
{
	return "http://" + loopbackHost + ":" + std::to_string(loopbackPort) + "/oauth/callback";
}

AppConfig
AppConfig::Defaults()
{
	AppConfig config;
	Site demo;
	demo.id = "demo";
	demo.name = "Exponential Demo";
	demo.baseUrl = "https://demo.exponential.earth";
	demo.fromConfig = true;
	config.sites.push_back(demo);
	return config;
}

AppConfig
AppConfig::FromJson(const std::string& text, std::vector<std::string>* warnings)
{
	AppConfig config = Defaults();
	std::string error;
	Json root = Json::Parse(text, &error);
	if (!root.IsObject()) {
		if (warnings != nullptr)
			warnings->push_back("the configuration is not a JSON object: " + error);
		return config;
	}
	Known(root, "", {"$schema", "app", "support", "brand", "sites", "modes", "features", "media", "locales",
		"defaultLocale", "apple", "windows", "haiku"}, warnings);

	const Json& app = root["app"];
	Known(app, "app.", {"name", "shortName", "bundleId", "urlScheme", "webOrigin", "supportUrl", "privacyUrl",
		"sourceUrl", "copyrightHolder", "copyrightStartYear"}, warnings);
	Text(app, "name", config.name);
	Text(app, "shortName", config.shortName);
	Text(app, "bundleId", config.bundleId);
	Text(app, "urlScheme", config.urlScheme);
	Text(app, "webOrigin", config.webOrigin);
	Text(app, "supportUrl", config.supportUrl);
	Text(app, "privacyUrl", config.privacyUrl);
	Text(app, "sourceUrl", config.sourceUrl);
	Text(app, "copyrightHolder", config.copyrightHolder);
	if (app["copyrightStartYear"].IsNumber())
		config.copyrightStartYear = (int)app["copyrightStartYear"].AsInt();

	const Json& support = root["support"];
	Known(support, "support.", {"forumUrl", "wikiUrl", "issuesUrl", "commercialUrl", "websiteUrl", "docsUrl",
		"headlessGuideUrl", "oauthGuideUrl", "flutterWebUrl", "webAppUrl", "webAppAboutUrl"}, warnings);
	Text(support, "forumUrl", config.forumUrl);
	Text(support, "wikiUrl", config.wikiUrl);
	Text(support, "issuesUrl", config.issuesUrl);
	Text(support, "commercialUrl", config.commercialUrl);
	Text(support, "websiteUrl", config.websiteUrl);
	Text(support, "docsUrl", config.docsUrl);
	Text(support, "headlessGuideUrl", config.headlessGuideUrl);
	Text(support, "oauthGuideUrl", config.oauthGuideUrl);
	Text(support, "flutterWebUrl", config.flutterWebUrl);
	Text(support, "webAppUrl", config.webAppUrl);
	Text(support, "webAppAboutUrl", config.webAppAboutUrl);

	const Json& brand = root["brand"];
	Known(brand, "brand.", {"primary", "secondary", "logo", "logoDark", "appIcon", "fontFamily"}, warnings);
	Text(brand, "primary", config.primary);
	Text(brand, "secondary", config.secondary);

	const Json& sites = root["sites"];
	Known(sites, "sites.", {"default", "allowUserSites", "list"}, warnings);
	Text(sites, "default", config.defaultSite);
	Flag(sites, "allowUserSites", config.allowUserSites);
	if (sites["list"].IsArray()) {
		config.sites.clear();
		for (const Json& item : sites["list"].Items()) {
			Site site = Site::FromJson(item);
			if (site.id.empty() || site.baseUrl.empty()) {
				if (warnings != nullptr)
					warnings->push_back("a site without id or baseUrl is ignored");
				continue;
			}
			site.fromConfig = true;
			config.sites.push_back(site);
		}
	}

	const Json& modes = root["modes"];
	Known(modes, "modes.", {"reader", "editor", "admin"}, warnings);
	Flag(modes, "reader", config.reader);
	Flag(modes, "editor", config.editor);
	Flag(modes, "admin", config.admin);

	const Json& features = root["features"];
	Known(features, "features.", {"offline", "bookmarks", "share", "requireAltText"}, warnings);
	Flag(features, "offline", config.offline);
	Flag(features, "bookmarks", config.bookmarks);
	Flag(features, "share", config.share);
	Flag(features, "requireAltText", config.requireAltText);

	const Json& media = root["media"];
	Known(media, "media.", {"defaultParentLocationId", "imageAlias", "thumbnailAlias"}, warnings);
	config.defaultParentLocationId = media.Int("defaultParentLocationId", 0);
	Text(media, "imageAlias", config.imageAlias);
	Text(media, "thumbnailAlias", config.thumbnailAlias);

	if (root["locales"].IsArray()) {
		config.locales.clear();
		for (const Json& item : root["locales"].Items())
			if (item.IsString())
				config.locales.push_back(item.AsString());
	}
	Text(root, "defaultLocale", config.defaultLocale);

	const Json& haiku = root["haiku"];
	Known(haiku, "haiku.", {"signature", "loopbackHost", "loopbackPort"}, warnings);
	Text(haiku, "signature", config.haikuSignature);
	Text(haiku, "loopbackHost", config.loopbackHost);
	if (haiku["loopbackPort"].IsNumber())
		config.loopbackPort = (int)haiku["loopbackPort"].AsInt();
	return config;
}

} // namespace expapp
