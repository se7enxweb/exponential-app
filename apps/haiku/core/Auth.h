// SPDX-License-Identifier: GPL-2.0-or-later
// Sign-in (spec 6): OAuth 2 authorization code with PKCE S256, and the pieces around it that need no network.
#ifndef EXP_CORE_AUTH_H
#define EXP_CORE_AUTH_H

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace expapp {

std::vector<uint8_t> Sha256(const std::string& data);
std::string Base64Url(const std::vector<uint8_t>& bytes);
std::string UrlEncode(const std::string& text);
std::string UrlDecode(const std::string& text);
// "a=1&b=2" into a map (the last value of a repeated key wins).
std::map<std::string, std::string> ParseQuery(const std::string& query);

struct Pkce {
	std::string verifier;
	std::string challenge;
	std::string state;

	// The verifier is 64 characters of [A-Za-z0-9-._~] and the state 32 bytes base64url; random comes from the
	// caller (the system's random source on Haiku, fixed bytes in tests).
	static Pkce FromRandom(const std::vector<uint8_t>& random96);
	static std::string Challenge(const std::string& verifier);
};

std::string AuthorizeUrl(const std::string& baseUrl, const std::string& clientId, const std::string& redirect,
	const Pkce& pkce);

struct Callback {
	bool ok = false;
	std::string code;
	std::string error;	// OAuth error, or "state_mismatch" / "no_code"
};

// The redirect target (a full URL or "/oauth/callback?code=..."), checked against the expected state.
Callback ParseCallback(const std::string& target, const std::string& expectedState);

std::string TokenEndpoint(const std::string& baseUrl);
std::string AuthorizationCodeBody(const std::string& clientId, const std::string& code, const std::string& redirect,
	const std::string& verifier);
std::string RefreshBody(const std::string& clientId, const std::string& refreshToken);

struct Tokens {
	std::string accessToken;
	std::string refreshToken;
	int64_t expiresAt = 0;	// seconds since the epoch
	std::string error;

	bool Valid() const { return !accessToken.empty(); }
	// Refresh 60 s before expiry (spec 6).
	bool NeedsRefresh(int64_t now) const { return expiresAt > 0 && now >= expiresAt - 60; }
	// API keys (expk_...) never expire and are never refreshed.
	bool IsApiKey() const { return accessToken.rfind("expk_", 0) == 0; }

	std::string Serialize() const;
	static Tokens Deserialize(const std::string& text);
};

Tokens ParseTokenAnswer(const std::string& body, int64_t now);

// The answer to one request on the loopback listener: the target of "GET <target> HTTP/1.1", or empty.
std::string LoopbackRequestTarget(const std::string& request);

} // namespace expapp

#endif
