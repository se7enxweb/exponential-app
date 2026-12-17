// SPDX-License-Identifier: GPL-2.0-or-later
#include "Auth.h"

#include <cstring>

#include "JsonValue.h"

namespace expapp {

namespace {

const uint32_t kK[64] = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};

inline uint32_t
Rotr(uint32_t x, int n)
{
	return (x >> n) | (x << (32 - n));
}

const char* kUnreserved = "-._~";

bool
IsUnreserved(unsigned char c)
{
	return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || strchr(kUnreserved, c);
}

} // namespace

std::vector<uint8_t>
Sha256(const std::string& data)
{
	uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
		0x5be0cd19};
	std::vector<uint8_t> message(data.begin(), data.end());
	uint64_t bitLength = (uint64_t)data.size() * 8;
	message.push_back(0x80);
	while (message.size() % 64 != 56)
		message.push_back(0);
	for (int i = 7; i >= 0; i--)
		message.push_back((uint8_t)(bitLength >> (i * 8)));

	for (size_t chunk = 0; chunk < message.size(); chunk += 64) {
		uint32_t w[64];
		for (int i = 0; i < 16; i++) {
			w[i] = ((uint32_t)message[chunk + i * 4] << 24) | ((uint32_t)message[chunk + i * 4 + 1] << 16)
				| ((uint32_t)message[chunk + i * 4 + 2] << 8) | (uint32_t)message[chunk + i * 4 + 3];
		}
		for (int i = 16; i < 64; i++) {
			uint32_t s0 = Rotr(w[i - 15], 7) ^ Rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
			uint32_t s1 = Rotr(w[i - 2], 17) ^ Rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
			w[i] = w[i - 16] + s0 + w[i - 7] + s1;
		}
		uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
		for (int i = 0; i < 64; i++) {
			uint32_t s1 = Rotr(e, 6) ^ Rotr(e, 11) ^ Rotr(e, 25);
			uint32_t ch = (e & f) ^ (~e & g);
			uint32_t t1 = hh + s1 + ch + kK[i] + w[i];
			uint32_t s0 = Rotr(a, 2) ^ Rotr(a, 13) ^ Rotr(a, 22);
			uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
			uint32_t t2 = s0 + maj;
			hh = g;
			g = f;
			f = e;
			e = d + t1;
			d = c;
			c = b;
			b = a;
			a = t1 + t2;
		}
		h[0] += a;
		h[1] += b;
		h[2] += c;
		h[3] += d;
		h[4] += e;
		h[5] += f;
		h[6] += g;
		h[7] += hh;
	}
	std::vector<uint8_t> digest;
	for (uint32_t word : h)
		for (int i = 3; i >= 0; i--)
			digest.push_back((uint8_t)(word >> (i * 8)));
	return digest;
}

std::string
Base64Url(const std::vector<uint8_t>& bytes)
{
	static const char* kAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
	std::string out;
	size_t i = 0;
	for (; i + 2 < bytes.size(); i += 3) {
		uint32_t n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
		out += kAlphabet[(n >> 18) & 63];
		out += kAlphabet[(n >> 12) & 63];
		out += kAlphabet[(n >> 6) & 63];
		out += kAlphabet[n & 63];
	}
	if (i + 1 == bytes.size()) {
		uint32_t n = bytes[i] << 16;
		out += kAlphabet[(n >> 18) & 63];
		out += kAlphabet[(n >> 12) & 63];
	} else if (i + 2 == bytes.size()) {
		uint32_t n = (bytes[i] << 16) | (bytes[i + 1] << 8);
		out += kAlphabet[(n >> 18) & 63];
		out += kAlphabet[(n >> 12) & 63];
		out += kAlphabet[(n >> 6) & 63];
	}
	return out;
}

std::string
UrlEncode(const std::string& text)
{
	static const char* kHex = "0123456789ABCDEF";
	std::string out;
	for (unsigned char c : text) {
		if (IsUnreserved(c)) {
			out += (char)c;
		} else {
			out += '%';
			out += kHex[c >> 4];
			out += kHex[c & 15];
		}
	}
	return out;
}

std::string
UrlDecode(const std::string& text)
{
	std::string out;
	for (size_t i = 0; i < text.size(); i++) {
		char c = text[i];
		if (c == '+') {
			out += ' ';
		} else if (c == '%' && i + 2 < text.size()) {
			auto hex = [](char h) -> int {
				if (h >= '0' && h <= '9')
					return h - '0';
				if (h >= 'a' && h <= 'f')
					return h - 'a' + 10;
				if (h >= 'A' && h <= 'F')
					return h - 'A' + 10;
				return -1;
			};
			int high = hex(text[i + 1]);
			int low = hex(text[i + 2]);
			if (high < 0 || low < 0) {
				out += c;
				continue;
			}
			out += (char)(high * 16 + low);
			i += 2;
		} else {
			out += c;
		}
	}
	return out;
}

std::map<std::string, std::string>
ParseQuery(const std::string& query)
{
	std::map<std::string, std::string> result;
	size_t start = 0;
	while (start <= query.size()) {
		size_t end = query.find('&', start);
		if (end == std::string::npos)
			end = query.size();
		std::string pair = query.substr(start, end - start);
		if (!pair.empty()) {
			size_t equals = pair.find('=');
			if (equals == std::string::npos)
				result[UrlDecode(pair)] = "";
			else
				result[UrlDecode(pair.substr(0, equals))] = UrlDecode(pair.substr(equals + 1));
		}
		start = end + 1;
	}
	return result;
}

Pkce
Pkce::FromRandom(const std::vector<uint8_t>& random)
{
	static const char* kVerifierChars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";
	Pkce pkce;
	for (size_t i = 0; i < 64; i++)
		pkce.verifier += kVerifierChars[(i < random.size() ? random[i] : (uint8_t)i) % 66];
	std::vector<uint8_t> state;
	for (size_t i = 64; i < 96; i++)
		state.push_back(i < random.size() ? random[i] : (uint8_t)(i * 7));
	pkce.state = Base64Url(state);
	pkce.challenge = Challenge(pkce.verifier);
	return pkce;
}

std::string
Pkce::Challenge(const std::string& verifier)
{
	return Base64Url(Sha256(verifier));
}

std::string
AuthorizeUrl(const std::string& baseUrl, const std::string& clientId, const std::string& redirect, const Pkce& pkce)
{
	return baseUrl + "/oauth/authorize?response_type=code&client_id=" + UrlEncode(clientId) + "&redirect_uri="
		+ UrlEncode(redirect) + "&state=" + UrlEncode(pkce.state) + "&code_challenge=" + UrlEncode(pkce.challenge)
		+ "&code_challenge_method=S256";
}

Callback
ParseCallback(const std::string& target, const std::string& expectedState)
{
	Callback callback;
	size_t question = target.find('?');
	std::string query = question == std::string::npos ? std::string() : target.substr(question + 1);
	size_t hash = query.find('#');
	if (hash != std::string::npos)
		query = query.substr(0, hash);
	auto values = ParseQuery(query);
	if (values.count("error")) {
		callback.error = values["error"];
		return callback;
	}
	if (values["state"] != expectedState || expectedState.empty()) {
		callback.error = "state_mismatch";
		return callback;
	}
	if (values["code"].empty()) {
		callback.error = "no_code";
		return callback;
	}
	callback.ok = true;
	callback.code = values["code"];
	return callback;
}

std::string
TokenEndpoint(const std::string& baseUrl)
{
	return baseUrl + "/api/auth/v1/oauth/token";
}

std::string
AuthorizationCodeBody(const std::string& clientId, const std::string& code, const std::string& redirect,
	const std::string& verifier)
{
	return "grant_type=authorization_code&client_id=" + UrlEncode(clientId) + "&code=" + UrlEncode(code)
		+ "&redirect_uri=" + UrlEncode(redirect) + "&code_verifier=" + UrlEncode(verifier);
}

std::string
RefreshBody(const std::string& clientId, const std::string& refreshToken)
{
	return "grant_type=refresh_token&refresh_token=" + UrlEncode(refreshToken) + "&client_id=" + UrlEncode(clientId);
}

std::string
Tokens::Serialize() const
{
	Json json = Json::MakeObject();
	json.Set("accessToken", Json::MakeString(accessToken));
	json.Set("refreshToken", Json::MakeString(refreshToken));
	json.Set("expiresAt", Json::MakeNumber((double)expiresAt));
	return json.Dump();
}

Tokens
Tokens::Deserialize(const std::string& text)
{
	Tokens tokens;
	Json json = Json::Parse(text);
	if (json.IsObject()) {
		tokens.accessToken = json.Str("accessToken");
		tokens.refreshToken = json.Str("refreshToken");
		tokens.expiresAt = json.Int("expiresAt", 0);
	} else if (!text.empty() && text[0] != '{') {
		// A personal API key stored as it is.
		tokens.accessToken = text;
	}
	return tokens;
}

Tokens
ParseTokenAnswer(const std::string& body, int64_t now)
{
	Tokens tokens;
	Json json = Json::Parse(body);
	if (!json.IsObject()) {
		tokens.error = "invalid_response";
		return tokens;
	}
	if (json.Has("error")) {
		tokens.error = json.Str("error");
		return tokens;
	}
	tokens.accessToken = json.Str("access_token");
	tokens.refreshToken = json.Str("refresh_token");
	int64_t expiresIn = json.Int("expires_in", 0);
	tokens.expiresAt = expiresIn > 0 ? now + expiresIn : 0;
	if (tokens.accessToken.empty())
		tokens.error = "invalid_response";
	return tokens;
}

std::string
LoopbackRequestTarget(const std::string& request)
{
	if (request.compare(0, 4, "GET ") != 0)
		return std::string();
	size_t end = request.find(' ', 4);
	if (end == std::string::npos)
		return std::string();
	std::string target = request.substr(4, end - 4);
	if (target.compare(0, 15, "/oauth/callback") != 0)
		return std::string();
	return target;
}

} // namespace expapp
