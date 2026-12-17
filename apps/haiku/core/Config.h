// SPDX-License-Identifier: GPL-2.0-or-later
// The white-label configuration (spec 14): config/app.config.json, built into the app. Missing keys take the
// defaults of the spec; unknown keys are ignored with a warning.
#ifndef EXP_CORE_CONFIG_H
#define EXP_CORE_CONFIG_H

#include <string>
#include <vector>

#include "JsonValue.h"

namespace expapp {

struct Site {
	std::string id;
	std::string name;
	std::string baseUrl;
	std::string siteaccess;
	std::string clientId = "exponential-app";
	// Sign-in through the system browser back to http://127.0.0.1:<port>/oauth/callback (spec 6, gap G2 e/f).
	// Off until the site has registered that redirect for its public client.
	bool loopbackSignIn = false;
	bool fromConfig = false;

	Json ToJson() const;
	static Site FromJson(const Json& json);
};

struct AppConfig {
	// app
	std::string name = "Exponential";
	std::string shortName = "Exponential";
	std::string bundleId = "earth.exponential.app";
	std::string urlScheme = "earth.exponential.app";
	std::string webOrigin = "https://app.exponential.earth";
	std::string supportUrl = "https://exponential.earth/support";
	std::string privacyUrl = "https://github.com/se7enxweb/exponential-app/blob/main/docs/privacy.md";
	std::string sourceUrl = "https://github.com/se7enxweb/exponential-app";
	std::string copyrightHolder = "Exponential Foundation and 7x";
	int copyrightStartYear = 1998;

	// support
	std::string forumUrl = "https://share.exponential.earth";
	std::string wikiUrl = "https://ezpedia.exponential.earth";
	std::string issuesUrl = "https://github.com/se7enxweb/exponential-app/issues";
	std::string commercialUrl = "https://se7enx.com";
	std::string websiteUrl = "https://exponential.earth";
	std::string docsUrl = "https://doc.exponential.earth";
	std::string headlessGuideUrl = "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md";
	std::string oauthGuideUrl = "https://doc.exponential.earth/exphelp/viewer/headless/authentication.md";
	std::string flutterWebUrl = "https://se7enxweb.github.io/exponential-app/";
	std::string webAppUrl = "https://se7enxweb.github.io/exponential-app/web/";
	std::string webAppAboutUrl = "https://se7enxweb.github.io/exponential-app/web/about";

	// brand
	std::string primary = "#F15A28";
	std::string secondary = "#1F5FD6";

	// sites
	std::string defaultSite = "demo";
	bool allowUserSites = true;
	std::vector<Site> sites;

	// modes, features, media
	bool reader = true;
	bool editor = true;
	bool admin = true;
	bool offline = true;
	bool bookmarks = true;
	bool share = true;
	bool requireAltText = true;
	long long defaultParentLocationId = 0;
	std::string imageAlias = "large";
	std::string thumbnailAlias = "small";

	std::vector<std::string> locales = {"en", "de"};
	std::string defaultLocale = "en";

	// haiku (optional object): the application signature and the loopback redirect.
	std::string haikuSignature;	// default application/x-vnd.<bundleId>.haiku
	std::string loopbackHost = "127.0.0.1";
	int loopbackPort = 47913;

	std::string Signature() const;
	std::string LoopbackRedirect() const;

	static AppConfig Defaults();
	static AppConfig FromJson(const std::string& text, std::vector<std::string>* warnings = nullptr);
};

} // namespace expapp

#endif
