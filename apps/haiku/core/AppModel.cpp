// SPDX-License-Identifier: GPL-2.0-or-later
#include "AppModel.h"

#include <cctype>
#include <cstdio>

#include "HttpCache.h"

namespace expapp {

std::string
BuildInfo::BranchLine() const
{
	std::string out = line;
	if (!branch.empty())
		out += " \xC2\xB7 " + branch;
	if (!commit.empty())
		out += " \xC2\xB7 " + commit;
	return out;
}

std::string
CopyrightLine(const AppConfig& config, const BuildInfo& build)
{
	std::string year = build.buildDate.size() >= 4 ? build.buildDate.substr(0, 4) : std::string("2026");
	return "Copyright (C) " + std::to_string(config.copyrightStartYear) + " - " + year + " "
		+ config.copyrightHolder + " and contributors";
}

std::vector<AboutSection>
BuildAbout(const AppConfig& config, const BuildInfo& build)
{
	std::vector<AboutSection> sections;

	AboutSection program;
	program.id = "program";
	program.lines.push_back(config.name);
	program.lines.push_back("Built on the Exponential App");
	sections.push_back(program);

	AboutSection version;
	version.id = "version";
	version.heading = "Version";
	version.lines.push_back(build.version);
	version.lines.push_back(build.BranchLine());
	version.lines.push_back(build.tag.empty() ? std::string("Development build") : build.tag);
	version.lines.push_back(build.released);
	sections.push_back(version);

	AboutSection documentation;
	documentation.id = "documentation";
	documentation.heading = "Documentation";
	documentation.links.push_back({"doc.exponential.earth \xE2\x80\x94 Documentation", config.docsUrl, true});
	documentation.links.push_back({"Headless contract guide", config.headlessGuideUrl, false});
	documentation.links.push_back({"OAuth for apps guide", config.oauthGuideUrl, false});
	documentation.links.push_back({"eZpedia", config.wikiUrl, false});
	documentation.links.push_back({"exponential.earth", config.websiteUrl, false});
	sections.push_back(documentation);

	AboutSection tryOnline;
	tryOnline.id = "try";
	tryOnline.heading = "Try it online";
	tryOnline.links.push_back({"Flutter web app", config.flutterWebUrl, false});
	tryOnline.links.push_back({"Web app", config.webAppUrl, false});
	tryOnline.links.push_back({"About the web app", config.webAppAboutUrl, false});
	sections.push_back(tryOnline);

	AboutSection copyright;
	copyright.id = "copyright";
	copyright.heading = "Copyright";
	copyright.lines.push_back(CopyrightLine(config, build));
	sections.push_back(copyright);

	AboutSection license;
	license.id = "license";
	license.heading = "License";
	license.lines.push_back("GNU General Public License v2.0 or later (GPL-2.0-or-later)");
	license.links.push_back({"Show the license", "app:license", false});
	sections.push_back(license);

	AboutSection credits;
	credits.id = "credits";
	credits.heading = "Credits";
	credits.lines.push_back("7x");
	std::string contributors;
	for (const std::string& name : build.contributors)
		contributors += (contributors.empty() ? "" : ", ") + name;
	if (!contributors.empty())
		credits.lines.push_back(contributors);
	credits.lines.push_back("The Exponential community");
	credits.links.push_back({"Open-source components", "app:components", false});
	sections.push_back(credits);

	AboutSection support;
	support.id = "support";
	support.heading = "Support";
	support.links.push_back({"Forum", config.forumUrl, false});
	support.links.push_back({"eZpedia", config.wikiUrl, false});
	support.links.push_back({"Issues", config.issuesUrl, false});
	support.links.push_back({"Commercial support by 7x", config.commercialUrl, false});
	sections.push_back(support);

	AboutSection extending;
	extending.id = "extending";
	extending.heading = "Extending";
	extending.lines.push_back("White-label configuration: config/app.config.json");
	extending.lines.push_back("Field editors: apps/haiku/core/FieldCodec.cpp (spec 9)");
	extending.lines.push_back("Client library: exponentialcms-client-haiku");
	extending.links.push_back({"Source code", config.sourceUrl, false});
	sections.push_back(extending);

	AboutSection build_;
	build_.id = "build";
	build_.heading = "Build your own";
	build_.lines.push_back("Clone the repository, edit config/app.config.json, then build apps/haiku as its README says.");
	build_.links.push_back({"Store checklist", config.sourceUrl + "/blob/main/store/OWNER-CHECKLIST.md", false});
	sections.push_back(build_);

	AboutSection links;
	links.id = "links";
	links.heading = "Links";
	links.links.push_back({"exponential.earth", config.websiteUrl, false});
	links.links.push_back({"doc.exponential.earth", config.docsUrl, false});
	links.links.push_back({"Privacy", config.privacyUrl, false});
	sections.push_back(links);
	return sections;
}

std::vector<DocPlace>
DocumentationPlaces(const AppConfig& config)
{
	return {
		{"about", "doc.exponential.earth \xE2\x80\x94 Documentation", config.docsUrl, ""},
		{"settings", "Help & documentation", config.docsUrl, ""},
		{"menu", config.name + " Documentation", config.docsUrl, "F1"},
	};
}

std::vector<LinkItem>
HelpMenu(const AppConfig& config)
{
	std::vector<LinkItem> items;
	for (const DocPlace& place : DocumentationPlaces(config))
		if (place.place == "menu")
			items.push_back({place.label, place.url, true});
	items.push_back({"Headless contract guide", config.headlessGuideUrl, false});
	items.push_back({"OAuth for apps guide", config.oauthGuideUrl, false});
	items.push_back({"Report an issue", config.issuesUrl, false});
	return items;
}

std::set<std::string>
ParseFeatureSets(int status, const std::string& body)
{
	std::set<std::string> sets;
	if (status < 200 || status >= 300)
		return sets;
	Json json = Json::Parse(body);
	const Json& list = json.IsArray() ? json : json["sets"];
	if (list.IsArray()) {
		for (const Json& item : list.Items()) {
			if (item.IsString())
				sets.insert(item.AsString());
			else if (item.IsObject() && !item.Str("name").empty() && item.Flag("enabled", true))
				sets.insert(item.Str("name", item.Str("id")));
		}
	} else if (list.IsObject()) {
		for (const auto& member : list.Members())
			if (!member.second.IsBool() || member.second.AsBool())
				sets.insert(member.first);
	}
	// Operations named "<set>.<operation>" also name their set.
	for (const Json& op : json["operations"].Items()) {
		std::string name = op.IsString() ? op.AsString() : op.Str("name");
		size_t dot = name.find('.');
		if (dot != std::string::npos)
			sets.insert(name.substr(0, dot));
	}
	return sets;
}

Modes
ComputeModes(const AppConfig& config, bool signedIn, const std::string& accessCheck,
	const std::set<std::string>& featureSets, bool anonymousUser)
{
	Modes modes;
	modes.reader = config.reader;
	if (!signedIn)
		return modes;
	Json json = Json::Parse(accessCheck);
	const Json& items = json.IsArray() ? json : json["items"];
	if (items.IsArray() && items.Size() > 0) {
		for (const Json& item : items.Items()) {
			std::string function = item.Str("module") + "/" + item.Str("function");
			if (item.Has("function") && item.Str("function").find('/') != std::string::npos)
				function = item.Str("function");
			std::string access = item.Str("access");
			bool allowed = access == "yes" || access == "limited";
			if (!allowed)
				continue;
			if (function == "content/create" || function == "content/edit")
				modes.editor = true;
			if (function == "setup/managecache" || function == "setup/system_info" || function == "user/read")
				modes.admin = true;
		}
	} else {
		modes.editor = !anonymousUser;
		static const char* kAdminSets[] = {"editorial", "notifications", "users", "cache", "health", "analytics"};
		for (const char* set : kAdminSets)
			modes.admin = modes.admin || featureSets.count(set) > 0;
		modes.admin = modes.admin && !anonymousUser;
	}
	modes.editor = modes.editor && config.editor;
	modes.admin = modes.admin && config.admin;
	return modes;
}

std::string
NormalizeSiteUrl(const std::string& input)
{
	std::string url;
	for (char c : input)
		if (!isspace((unsigned char)c))
			url += c;
	if (url.empty())
		return url;
	if (url.find("://") == std::string::npos)
		url = "https://" + url;
	size_t api = url.find("/api/content/v");
	if (api != std::string::npos)
		url = url.substr(0, api);
	while (!url.empty() && url.back() == '/')
		url.pop_back();
	return url;
}

SiteCheck
CheckSiteAnswer(const std::string& url, int status, const std::string& body, bool allowHttp)
{
	if (url.compare(0, 8, "https://") != 0 && !(allowHttp && url.compare(0, 7, "http://") == 0))
		return SiteCheck::NotHttps;
	if (status == 0)
		return SiteCheck::NotReachable;
	Json json = Json::Parse(body);
	if (status == 404) {
		std::string code = json.Str("code", json.Str("error"));
		if (code == "DISABLED" || code == "disabled")
			return SiteCheck::ApiDisabled;
		return json.IsObject() ? SiteCheck::TooOld : SiteCheck::NotExponential;
	}
	if (status < 200 || status >= 300)
		return SiteCheck::NotExponential;
	if (!json.IsObject() || !json.Has("api"))
		return SiteCheck::NotExponential;
	return SiteCheck::Ok;
}

std::string
SiteIdFor(const std::string& url, const std::vector<Site>& existing)
{
	std::string host = url;
	size_t scheme = host.find("://");
	if (scheme != std::string::npos)
		host = host.substr(scheme + 3);
	host = host.substr(0, host.find('/'));
	std::string id;
	for (char c : Lowercase(host))
		id += isalnum((unsigned char)c) ? c : '-';
	if (id.empty())
		id = "site";
	std::string candidate = id;
	for (int n = 2;; n++) {
		bool taken = false;
		for (const Site& site : existing)
			taken = taken || site.id == candidate;
		if (!taken)
			return candidate;
		candidate = id + "-" + std::to_string(n);
	}
}

std::string
GraphQLRequest(const std::string& document, const std::string& operation, const Json& variables)
{
	Json request = Json::MakeObject();
	request.Set("query", Json::MakeString(document));
	request.Set("operationName", Json::MakeString(operation));
	request.Set("variables", variables.IsObject() ? variables : Json::MakeObject());
	return request.Dump();
}

std::string
MultipartUpload(const std::string& boundary, const std::string& document, const Json& variables,
	const std::string& fileName, const std::string& mimeType, const std::string& bytes)
{
	Json withFile = variables.IsObject() ? variables : Json::MakeObject();
	withFile.Set("file", Json());
	Json operations = Json::MakeObject();
	operations.Set("query", Json::MakeString(document));
	operations.Set("operationName", Json::MakeString("UploadImage"));
	operations.Set("variables", withFile);
	std::string safeName;
	for (char c : fileName)
		safeName += (c == '"' || c == '\r' || c == '\n') ? '_' : c;
	std::string body;
	body += "--" + boundary + "\r\n";
	body += "Content-Disposition: form-data; name=\"operations\"\r\n\r\n";
	body += operations.Dump() + "\r\n";
	body += "--" + boundary + "\r\n";
	body += "Content-Disposition: form-data; name=\"map\"\r\n\r\n";
	body += "{\"0\":[\"variables.file\"]}\r\n";
	body += "--" + boundary + "\r\n";
	body += "Content-Disposition: form-data; name=\"0\"; filename=\"" + safeName + "\"\r\n";
	body += "Content-Type: " + mimeType + "\r\n\r\n";
	body += bytes + "\r\n";
	body += "--" + boundary + "--\r\n";
	return body;
}

std::string
RemoteIdFrom(const std::vector<uint8_t>& random)
{
	static const char* kHex = "0123456789abcdef";
	uint8_t bytes[16] = {0};
	for (size_t i = 0; i < 16 && i < random.size(); i++)
		bytes[i] = random[i];
	bytes[6] = (uint8_t)((bytes[6] & 0x0F) | 0x40);
	bytes[8] = (uint8_t)((bytes[8] & 0x3F) | 0x80);
	std::string uuid;
	for (int i = 0; i < 16; i++) {
		if (i == 4 || i == 6 || i == 8 || i == 10)
			uuid += '-';
		uuid += kHex[bytes[i] >> 4];
		uuid += kHex[bytes[i] & 15];
	}
	return "app-" + uuid;
}

std::string
FormatBytes(int64_t bytes)
{
	char buffer[32];
	if (bytes < 1024)
		snprintf(buffer, sizeof(buffer), "%lld B", (long long)bytes);
	else if (bytes < 1024 * 1024)
		snprintf(buffer, sizeof(buffer), "%.1f KB", bytes / 1024.0);
	else if (bytes < 1024LL * 1024 * 1024)
		snprintf(buffer, sizeof(buffer), "%.1f MB", bytes / (1024.0 * 1024));
	else
		snprintf(buffer, sizeof(buffer), "%.2f GB", bytes / (1024.0 * 1024 * 1024));
	return buffer;
}

} // namespace expapp

namespace expapp {

std::string
GraphQLOperation(const std::string& documents, const std::string& name)
{
	std::string result;
	std::string comments;
	bool inside = false;
	size_t start = 0;
	while (start < documents.size()) {
		size_t end = documents.find('\n', start);
		if (end == std::string::npos)
			end = documents.size();
		std::string line = documents.substr(start, end - start);
		start = end + 1;
		size_t first = line.find_first_not_of(" \t\r");
		std::string trimmed = first == std::string::npos ? std::string() : line.substr(first);
		bool opens = trimmed.compare(0, 6, "query ") == 0 || trimmed.compare(0, 9, "mutation ") == 0
			|| trimmed.compare(0, 9, "fragment ") == 0;
		if (opens) {
			if (inside)
				break;
			size_t nameStart = trimmed.find(' ') + 1;
			size_t nameEnd = trimmed.find_first_of(" ({", nameStart);
			if (trimmed.substr(nameStart, nameEnd - nameStart) == name) {
				inside = true;
				result = comments;
			}
			comments.clear();
		} else if (!inside && trimmed.compare(0, 1, "#") == 0) {
			comments += line + "\n";
			continue;
		} else if (!inside) {
			comments.clear();
		}
		if (inside)
			result += line + "\n";
	}
	while (!result.empty() && (result.back() == '\n' || result.back() == ' '))
		result.pop_back();
	return inside ? result : std::string();
}

} // namespace expapp
