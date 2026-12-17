// SPDX-License-Identifier: GPL-2.0-or-later
#include "Routes.h"

#include <cstdlib>
#include <vector>

#include "Auth.h"
#include "JsonValue.h"

namespace expapp {

namespace {

std::vector<std::string>
Split(const std::string& path)
{
	std::vector<std::string> parts;
	size_t start = 0;
	while (start < path.size()) {
		size_t end = path.find('/', start);
		if (end == std::string::npos)
			end = path.size();
		if (end > start)
			parts.push_back(UrlDecode(path.substr(start, end - start)));
		start = end + 1;
	}
	return parts;
}

bool
Number(const std::string& text, int64_t& value)
{
	if (text.empty())
		return false;
	for (char c : text)
		if (c < '0' || c > '9')
			return false;
	value = strtoll(text.c_str(), nullptr, 10);
	return true;
}

ErrorKind
KindFromCode(const std::string& code)
{
	if (code == "UNAUTHENTICATED" || code == "invalid_token" || code == "expired_token")
		return ErrorKind::SignInAgain;
	if (code == "FORBIDDEN" || code == "forbidden")
		return ErrorKind::Forbidden;
	if (code == "NOT_FOUND" || code == "not_found")
		return ErrorKind::NotFound;
	if (code == "RATE_LIMITED" || code == "rate_limited")
		return ErrorKind::RateLimited;
	if (code == "BAD_USER_INPUT" || code == "bad_request" || code == "validation")
		return ErrorKind::BadInput;
	if (code == "CONFLICT" || code == "conflict")
		return ErrorKind::Conflict;
	if (code == "DISABLED" || code == "disabled")
		return ErrorKind::Disabled;
	if (code == "INTERNAL" || code == "INTERNAL_SERVER_ERROR")
		return ErrorKind::Server;
	return ErrorKind::Unknown;
}

} // namespace

Route
ParseRoute(const std::string& link, const std::string& scheme)
{
	Route route;
	std::string rest = link;
	if (!scheme.empty() && rest.compare(0, scheme.size() + 1, scheme + ":") == 0)
		rest = rest.substr(scheme.size() + 1);
	if (rest.compare(0, 2, "//") == 0)
		rest = rest.substr(1);
	size_t question = rest.find('?');
	if (question != std::string::npos) {
		route.query = ParseQuery(rest.substr(question + 1));
		rest = rest.substr(0, question);
	}
	std::vector<std::string> parts = Split(rest);
	size_t n = parts.size();
	int64_t number = 0;
	if (n == 0) {
		route.kind = Route::Home;
		return route;
	}
	const std::string& head = parts[0];
	if (head == "s" && n == 2) {
		route.kind = Route::Site;
		route.text = parts[1];
	} else if (head == "browse" && n == 1) {
		route.kind = Route::Browse;
	} else if (head == "browse" && n == 2 && Number(parts[1], number)) {
		route.kind = Route::Browse;
		route.id = number;
	} else if (head == "content" && n == 2 && Number(parts[1], number)) {
		route.kind = Route::Content;
		route.id = number;
	} else if (head == "location" && n == 2 && Number(parts[1], number)) {
		route.kind = Route::Location;
		route.id = number;
	} else if (head == "path") {
		route.kind = Route::Path;
		for (size_t i = 1; i < n; i++)
			route.text += "/" + parts[i];
		if (route.text.empty())
			route.text = "/";
	} else if (head == "search" && n == 1) {
		route.kind = Route::Search;
		route.text = route.query["q"];
	} else if (head == "saved" && n == 1) {
		route.kind = Route::Saved;
	} else if (head == "edit" && n == 2 && parts[1] == "drafts") {
		route.kind = Route::Drafts;
	} else if (head == "edit" && n == 2 && parts[1] == "new") {
		route.kind = Route::EditNew;
		Number(route.query["parent"], route.id);
		route.text = route.query["class"];
	} else if (head == "edit" && n == 2 && parts[1] == "media") {
		route.kind = Route::EditMedia;
	} else if (head == "edit" && n == 3 && Number(parts[1], number)) {
		route.id = number;
		if (parts[2] == "versions")
			route.kind = Route::Versions;
		else if (parts[2] == "locations")
			route.kind = Route::Locations;
		else if (parts[2] == "translations")
			route.kind = Route::Translations;
		else if (parts[2] == "current")
			route.kind = Route::Edit;
		else if (Number(parts[2], number)) {
			route.kind = Route::Edit;
			route.version = number;
		}
	} else if (head == "admin" && n == 1) {
		route.kind = Route::Admin;
	} else if (head == "admin" && n == 2) {
		const std::string& screen = parts[1];
		if (screen == "approvals")
			route.kind = Route::Approvals;
		else if (screen == "notifications")
			route.kind = Route::Notifications;
		else if (screen == "users")
			route.kind = Route::Users;
		else if (screen == "cache")
			route.kind = Route::Cache;
		else if (screen == "system")
			route.kind = Route::System;
	} else if (head == "settings" && n == 1) {
		route.kind = Route::Settings;
	} else if (head == "signin" && n == 1) {
		route.kind = Route::SignIn;
	} else if (head == "about" && n == 1) {
		route.kind = Route::About;
	} else if (head == "add-site" && n == 1) {
		route.kind = Route::AddSite;
		route.text = route.query["url"];
	} else if (head == "oauth" && n == 2 && parts[1] == "callback") {
		route.kind = Route::OAuthCallback;
	}
	return route;
}

std::string
RouteString(const Route& route)
{
	std::string id = std::to_string(route.id);
	switch (route.kind) {
		case Route::Home: return "/";
		case Route::Site: return "/s/" + UrlEncode(route.text);
		case Route::Browse: return route.id > 0 ? "/browse/" + id : "/browse";
		case Route::Content: return "/content/" + id;
		case Route::Location: return "/location/" + id;
		case Route::Path: return "/path" + route.text;
		case Route::Search: return route.text.empty() ? "/search" : "/search?q=" + UrlEncode(route.text);
		case Route::Saved: return "/saved";
		case Route::Drafts: return "/edit/drafts";
		case Route::EditNew: return "/edit/new?parent=" + id + "&class=" + UrlEncode(route.text);
		case Route::EditMedia: return "/edit/media";
		case Route::Edit: return "/edit/" + id + "/" + (route.version > 0 ? std::to_string(route.version) : "current");
		case Route::Versions: return "/edit/" + id + "/versions";
		case Route::Locations: return "/edit/" + id + "/locations";
		case Route::Translations: return "/edit/" + id + "/translations";
		case Route::Admin: return "/admin";
		case Route::Approvals: return "/admin/approvals";
		case Route::Notifications: return "/admin/notifications";
		case Route::Users: return "/admin/users";
		case Route::Cache: return "/admin/cache";
		case Route::System: return "/admin/system";
		case Route::Settings: return "/settings";
		case Route::SignIn: return "/signin";
		case Route::About: return "/about";
		case Route::AddSite: return "/add-site?url=" + UrlEncode(route.text);
		case Route::OAuthCallback: return "/oauth/callback";
		case Route::Unknown: break;
	}
	return std::string();
}

ApiError
MapHttpError(int status, const std::string& body, const std::string& retryAfter, const std::string& requestId)
{
	ApiError error;
	error.requestId = requestId;
	if (status >= 200 && status < 300) {
		error = MapGraphQLErrors(body);
		error.requestId = requestId;
		return error;
	}
	Json json = Json::Parse(body);
	std::string code = json.Str("code");
	if (code.empty())
		code = json.Str("error");
	error.message = json.Str("detail", json.Str("error_description", json.Str("message")));
	if (status == 0) {
		error.kind = ErrorKind::Network;
	} else if (status == 401) {
		error.kind = ErrorKind::SignInAgain;
	} else if (status == 403) {
		error.kind = ErrorKind::Forbidden;
	} else if (status == 404) {
		error.kind = (code == "DISABLED" || code == "disabled") ? ErrorKind::Disabled : ErrorKind::NotFound;
	} else if (status == 409) {
		error.kind = ErrorKind::Conflict;
	} else if (status == 429) {
		error.kind = ErrorKind::RateLimited;
		error.retryAfter = retryAfter.empty() ? 60 : atoi(retryAfter.c_str());
		if (error.retryAfter <= 0)
			error.retryAfter = 60;
	} else if (status == 400 || status == 422) {
		error.kind = ErrorKind::BadInput;
	} else if (status >= 500) {
		error.kind = ErrorKind::Server;
	} else {
		error.kind = code.empty() ? ErrorKind::Unknown : KindFromCode(code);
	}
	return error;
}

ApiError
MapGraphQLErrors(const std::string& body)
{
	ApiError error;
	Json json = Json::Parse(body);
	const Json& errors = json["errors"];
	if (!errors.IsArray() || errors.Size() == 0)
		return error;
	const Json& first = errors.At(0);
	error.message = first.Str("message");
	const Json& extensions = first["extensions"];
	error.kind = KindFromCode(extensions.Str("code"));
	error.field = extensions.Str("field");
	if (error.kind == ErrorKind::RateLimited)
		error.retryAfter = (int)extensions.Int("retryAfter", 60);
	return error;
}

} // namespace expapp
