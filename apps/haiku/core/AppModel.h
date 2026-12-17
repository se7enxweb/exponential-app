// SPDX-License-Identifier: GPL-2.0-or-later
// What the screens show, decided without any Haiku kit: the About screen (S2), the three places of the
// documentation link, the modes a user has (spec 2), the feature sets a site has switched on (spec 15), adding a
// site (spec 7) and the GraphQL requests the editor sends (spec 5).
#ifndef EXP_CORE_APPMODEL_H
#define EXP_CORE_APPMODEL_H

#include <cstdint>
#include <set>
#include <string>
#include <vector>

#include "Config.h"
#include "JsonValue.h"

namespace expapp {

struct BuildInfo {
	std::string version;
	std::string line;
	std::string branch;
	std::string commit;
	std::string tag;		// empty for an untagged build
	std::string released;
	std::string buildDate;
	std::vector<std::string> contributors;

	// "0.1 · main · a1b2c3d"
	std::string BranchLine() const;
};

// Every text of the models is the English source string; the Haiku views translate it with the Locale Kit.
struct LinkItem {
	std::string label;
	std::string url;
	bool primary = false;
};

struct AboutSection {
	std::string id;			// program, version, documentation, try, copyright, license, credits, support, extending, build, links
	std::string heading;	// empty for the program block
	std::vector<std::string> lines;
	std::vector<LinkItem> links;
};

std::string CopyrightLine(const AppConfig& config, const BuildInfo& build);
// S2 in the order of the spec. releasedFallback is used as the release line when the build has no tag.
std::vector<AboutSection> BuildAbout(const AppConfig& config, const BuildInfo& build);

// The documentation (support.docsUrl) is reachable from three places (spec S2).
struct DocPlace {
	std::string place;		// "about", "settings", "menu"
	std::string label;
	std::string url;
	std::string shortcut;	// "F1" for the menu item
};
std::vector<DocPlace> DocumentationPlaces(const AppConfig& config);

// The Help menu of the main window, in order (the first item is the documentation, F1).
std::vector<LinkItem> HelpMenu(const AppConfig& config);

// Feature sets switched on: GET /api/content/v1/operations (status 404 or no answer = none, gap G15).
std::set<std::string> ParseFeatureSets(int status, const std::string& body);

struct Modes {
	bool reader = true;
	bool editor = false;
	bool admin = false;
};
// accessCheck is the body of access.check?functions=content/create,content/edit,setup/managecache,
// setup/system_info,user/read (empty when the set is off); graphqlUser the Session query answer.
Modes ComputeModes(const AppConfig& config, bool signedIn, const std::string& accessCheck,
	const std::set<std::string>& featureSets, bool anonymousUser);

// Adding a site (spec 7): the answer of GET {url}/api/content/v1/version.
enum class SiteCheck { Ok, NotReachable, NotExponential, ApiDisabled, TooOld, NotHttps };
SiteCheck CheckSiteAnswer(const std::string& url, int status, const std::string& body, bool allowHttp = false);
// "https://www.example.com/" -> "https://www.example.com"; a host alone gets https://.
std::string NormalizeSiteUrl(const std::string& input);
// A site id (slug) from the host, unique among the existing ones.
std::string SiteIdFor(const std::string& url, const std::vector<Site>& existing);

// The one operation "query Name" / "mutation Name" of the shared documents, with the comment lines before it.
std::string GraphQLOperation(const std::string& documents, const std::string& name);
// {"query": document, "operationName": name, "variables": variables}
std::string GraphQLRequest(const std::string& document, const std::string& operation, const Json& variables);
// The GraphQL multipart request of contract/graphql/media.graphql (one file in part "0").
std::string MultipartUpload(const std::string& boundary, const std::string& document, const Json& variables,
	const std::string& fileName, const std::string& mimeType, const std::string& bytes);

// remoteId of new content: "app-<uuid>" (spec 15) from 16 random bytes.
std::string RemoteIdFrom(const std::vector<uint8_t>& random16);

// "12.4 MB" (the UI localizes the number with BNumberFormat where it can).
std::string FormatBytes(int64_t bytes);

} // namespace expapp

#endif
