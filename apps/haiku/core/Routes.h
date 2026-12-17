// SPDX-License-Identifier: GPL-2.0-or-later
// Routes and deep links (spec 3.3) and the error mapping (spec 15): the same on every platform.
#ifndef EXP_CORE_ROUTES_H
#define EXP_CORE_ROUTES_H

#include <cstdint>
#include <map>
#include <string>

namespace expapp {

struct Route {
	enum Kind {
		Unknown, Home, Site, Browse, Content, Location, Path, Search, Saved, Drafts, EditNew, EditMedia, Edit,
		Versions, Locations, Translations, Admin, Approvals, Notifications, Users, Cache, System, Settings, SignIn,
		About, AddSite, OAuthCallback
	};
	Kind kind = Unknown;
	int64_t id = 0;			// location, content or (EditNew) parent location id
	int64_t version = 0;	// Edit: the version; 0 = "current"
	std::string text;		// site id, url alias, class identifier
	std::map<std::string, std::string> query;
};

// "/browse/97", "earth.exponential.app:/content/12", "earth.exponential.app://location/5?x=1".
Route ParseRoute(const std::string& link, const std::string& scheme = std::string());
std::string RouteString(const Route& route);

enum class ErrorKind {
	None, Network, SignInAgain, Forbidden, NotFound, RateLimited, BadInput, Conflict, Disabled, Server, Unknown
};

struct ApiError {
	ErrorKind kind = ErrorKind::None;
	int retryAfter = 0;		// seconds, for RateLimited
	std::string requestId;	// X-Request-Id, for Server
	std::string field;		// BAD_USER_INPUT: the field the message belongs to
	std::string message;
};

// From an HTTP answer: status 0 = no answer (network). body may be problem+json, an OAuth error or GraphQL errors.
ApiError MapHttpError(int status, const std::string& body, const std::string& retryAfter = std::string(),
	const std::string& requestId = std::string());
// From a GraphQL answer's "errors" (extensions.code); None when there are no errors.
ApiError MapGraphQLErrors(const std::string& body);

} // namespace expapp

#endif
