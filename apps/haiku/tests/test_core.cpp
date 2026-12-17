// SPDX-License-Identifier: GPL-2.0-or-later
// JSON, configuration, sign-in, routes and error mapping, brand colors and the loopback redirect.
#include "Check.h"

#include <thread>

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include "Auth.h"
#include "Brand.h"
#include "Config.h"
#include "JsonValue.h"
#include "Loopback.h"
#include "Routes.h"

using namespace expapp;

TEST(json, keeps_key_order_and_types)
{
	Json json = Json::Parse("{\"b\":1,\"a\":[true,null,\"x\\u00e9\\ud83d\\ude00\"],\"c\":{\"d\":2.5}}");
	CHECK(json.IsObject());
	CHECK_EQ(json.Members().size(), (size_t)3);
	CHECK_EQ(json.Members()[0].first, "b");
	CHECK_EQ(json.Members()[1].first, "a");
	CHECK(json["a"].At(0).AsBool());
	CHECK(json["a"].At(1).IsNull());
	CHECK_EQ(json["a"].At(2).AsString(), "x\xC3\xA9\xF0\x9F\x98\x80");
	CHECK_EQ(json["c"]["d"].AsNumber(), 2.5);
	CHECK_EQ(json.Int("b"), 1);
	CHECK_EQ(Json::Parse(json.Dump()).Dump(), json.Dump());
}

TEST(json, rejects_broken_input)
{
	std::string error;
	CHECK(Json::Parse("{\"a\":}", &error).IsNull());
	CHECK(!error.empty());
	CHECK(Json::Parse("[1,2", &error).IsNull());
	CHECK(Json::Parse("{} x", &error).IsNull());
}

TEST(json, reads_the_recorded_answers)
{
	for (const char* name : {"version.json", "resolve-root.json", "children-97.json", "location-170.json"}) {
		std::string error;
		Json json = Json::Parse(check::ReadFixture(std::string("contract/fixtures/") + name), &error);
		CHECK(json.IsObject());
		CHECK_EQ(error, "");
	}
	Json page = Json::Parse(check::ReadFixture("contract/fixtures/children-97.json"));
	CHECK(page["items"].Size() > 0);
	CHECK(!page["items"].At(0).Str("name").empty());
}

TEST(config, repository_file_matches_the_defaults)
{
	std::vector<std::string> warnings;
	AppConfig config = AppConfig::FromJson(check::ReadFixture("config/app.config.json"), &warnings);
	CHECK_EQ(warnings.size(), (size_t)0);
	CHECK_EQ(config.name, "Exponential");
	CHECK_EQ(config.docsUrl, "https://doc.exponential.earth");
	CHECK_EQ(config.flutterWebUrl, "https://se7enxweb.github.io/exponential-app/");
	CHECK_EQ(config.webAppUrl, "https://se7enxweb.github.io/exponential-app/web/");
	CHECK_EQ(config.sites.size(), (size_t)1);
	CHECK_EQ(config.sites[0].id, "demo");
	CHECK_EQ(config.sites[0].baseUrl, "https://demo.exponential.earth");
	CHECK_EQ(config.sites[0].clientId, "exponential-app");
	CHECK(config.sites[0].fromConfig);
	CHECK_EQ(config.Signature(), "application/x-vnd.earth.exponential.app.haiku");
	CHECK_EQ(config.LoopbackRedirect(), "http://127.0.0.1:47913/oauth/callback");
	CHECK_EQ(config.primary, "#F15A28");
}

TEST(config, white_label_overrides_and_warnings)
{
	std::vector<std::string> warnings;
	AppConfig config = AppConfig::FromJson("{\"app\":{\"name\":\"News\",\"extra\":1},\"support\":{\"docsUrl\":"
		"\"https://docs.example.com\"},\"sites\":{\"allowUserSites\":false,\"list\":[{\"id\":\"n\",\"baseUrl\":"
		"\"https://news.example.com/\"}]},\"modes\":{\"admin\":false},\"haiku\":{\"loopbackPort\":5000}}", &warnings);
	CHECK_EQ(config.name, "News");
	CHECK_EQ(config.docsUrl, "https://docs.example.com");
	// Every other support address keeps its default.
	CHECK_EQ(config.webAppUrl, "https://se7enxweb.github.io/exponential-app/web/");
	CHECK(!config.allowUserSites);
	CHECK_EQ(config.sites[0].baseUrl, "https://news.example.com");
	CHECK_EQ(config.sites[0].name, "https://news.example.com");
	CHECK(!config.admin);
	CHECK(config.editor);
	CHECK_EQ(config.loopbackPort, 5000);
	CHECK_EQ(warnings.size(), (size_t)1);
	CHECK_EQ(warnings[0], "unknown key app.extra");
}

TEST(auth, sha256_and_the_rfc7636_vector)
{
	std::vector<uint8_t> digest = Sha256("abc");
	CHECK_EQ(Base64Url(digest), "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0");
	CHECK_EQ(Pkce::Challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
		"E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM");
	CHECK_EQ(Base64Url({0xFF}), "_w");
	CHECK_EQ(Base64Url({0xFB, 0xFF}), "-_8");
}

TEST(auth, pkce_authorize_and_callback)
{
	std::vector<uint8_t> random;
	for (int i = 0; i < 96; i++)
		random.push_back((uint8_t)(i * 37 + 11));
	Pkce pkce = Pkce::FromRandom(random);
	CHECK_EQ(pkce.verifier.size(), (size_t)64);
	CHECK_EQ(pkce.verifier.find_first_not_of(
		"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"), std::string::npos);
	CHECK_EQ(pkce.state.size(), (size_t)43);
	CHECK_EQ(pkce.challenge, Pkce::Challenge(pkce.verifier));

	std::string url = AuthorizeUrl("https://demo.exponential.earth", "exponential-app",
		"http://127.0.0.1:47913/oauth/callback", pkce);
	CHECK_EQ(url.find("https://demo.exponential.earth/oauth/authorize?response_type=code&client_id=exponential-app"
		"&redirect_uri=http%3A%2F%2F127.0.0.1%3A47913%2Foauth%2Fcallback&state="), (size_t)0);
	CHECK(url.find("&code_challenge=" + pkce.challenge + "&code_challenge_method=S256") != std::string::npos);

	Callback ok = ParseCallback("/oauth/callback?code=abc%2B1&state=" + pkce.state, pkce.state);
	CHECK(ok.ok);
	CHECK_EQ(ok.code, "abc+1");
	CHECK_EQ(ParseCallback("/oauth/callback?code=abc&state=other", pkce.state).error, "state_mismatch");
	CHECK_EQ(ParseCallback("/oauth/callback?error=access_denied&state=" + pkce.state, pkce.state).error,
		"access_denied");
	CHECK_EQ(ParseCallback("/oauth/callback?state=" + pkce.state, pkce.state).error, "no_code");
}

TEST(auth, token_requests_and_answers)
{
	CHECK_EQ(TokenEndpoint("https://a.example"), "https://a.example/api/auth/v1/oauth/token");
	CHECK_EQ(AuthorizationCodeBody("exponential-app", "c d", "http://127.0.0.1:47913/oauth/callback", "v"),
		"grant_type=authorization_code&client_id=exponential-app&code=c%20d&redirect_uri="
		"http%3A%2F%2F127.0.0.1%3A47913%2Foauth%2Fcallback&code_verifier=v");
	CHECK_EQ(RefreshBody("exponential-app", "r"), "grant_type=refresh_token&refresh_token=r&client_id=exponential-app");

	Tokens tokens = ParseTokenAnswer("{\"access_token\":\"a\",\"refresh_token\":\"r\",\"expires_in\":3600}", 1000);
	CHECK(tokens.Valid());
	CHECK_EQ(tokens.expiresAt, 4600);
	CHECK(!tokens.NeedsRefresh(4539));
	CHECK(tokens.NeedsRefresh(4540));
	CHECK_EQ(ParseTokenAnswer("{\"error\":\"invalid_grant\"}", 0).error, "invalid_grant");
	CHECK_EQ(Tokens::Deserialize(tokens.Serialize()).refreshToken, "r");

	Tokens key = Tokens::Deserialize("expk_123");
	CHECK(key.IsApiKey());
	CHECK(!key.NeedsRefresh(1 << 30));
}

TEST(auth, loopback_target)
{
	CHECK_EQ(LoopbackRequestTarget("GET /oauth/callback?code=1&state=2 HTTP/1.1\r\nHost: x\r\n\r\n"),
		"/oauth/callback?code=1&state=2");
	CHECK_EQ(LoopbackRequestTarget("GET /favicon.ico HTTP/1.1\r\n\r\n"), "");
	CHECK_EQ(LoopbackRequestTarget("POST /oauth/callback HTTP/1.1\r\n\r\n"), "");
}

TEST(auth, loopback_listener_receives_the_redirect)
{
	LoopbackListener listener;
	std::string error;
	CHECK(listener.Start("127.0.0.1", 0, &error));
	CHECK(listener.Port() > 0);
	CHECK(!LoopbackListener().Start("0.0.0.0", 0));
	std::string answer;
	std::thread browser([&]() {
		int fd = socket(AF_INET, SOCK_STREAM, 0);
		sockaddr_in address = {};
		address.sin_family = AF_INET;
		address.sin_port = htons((uint16_t)listener.Port());
		inet_pton(AF_INET, "127.0.0.1", &address.sin_addr);
		if (connect(fd, (sockaddr*)&address, sizeof(address)) == 0) {
			std::string request = "GET /oauth/callback?code=xyz&state=s HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n";
			send(fd, request.data(), request.size(), 0);
			char buffer[2048];
			ssize_t got;
			while ((got = recv(fd, buffer, sizeof(buffer), 0)) > 0)
				answer.append(buffer, (size_t)got);
		}
		close(fd);
	});
	std::string target = listener.WaitForCallback(5000, "Signed in", "Return to <the app>.");
	browser.join();
	CHECK_EQ(target, "/oauth/callback?code=xyz&state=s");
	CHECK_EQ(answer.find("HTTP/1.1 200 OK"), (size_t)0);
	CHECK(answer.find("Return to &lt;the app&gt;.") != std::string::npos);
	listener.Stop();
}

TEST(routes, every_route_of_the_spec)
{
	const char* routes[] = {"/", "/s/demo", "/browse", "/browse/97", "/content/12", "/location/170",
		"/path/recipes/power-up-smoothie", "/search?q=smoothie", "/saved", "/edit/drafts",
		"/edit/new?parent=2&class=article", "/edit/media", "/edit/12/3", "/edit/12/current", "/edit/12/versions",
		"/edit/12/locations", "/edit/12/translations", "/admin", "/admin/approvals", "/admin/notifications",
		"/admin/users", "/admin/cache", "/admin/system", "/settings", "/signin", "/about",
		"/add-site?url=https%3A%2F%2Fwww.example.com", "/oauth/callback"};
	for (const char* link : routes) {
		Route route = ParseRoute(link);
		CHECK(route.kind != Route::Unknown);
		CHECK_EQ(RouteString(route), link);
	}
	Route content = ParseRoute("earth.exponential.app.haiku://location/170", "earth.exponential.app.haiku");
	CHECK(content.kind == Route::Location);
	CHECK_EQ(content.id, 170);
	Route edit = ParseRoute("/edit/12/3?language=ger-DE");
	CHECK(edit.kind == Route::Edit);
	CHECK_EQ(edit.version, 3);
	CHECK_EQ(edit.query["language"], "ger-DE");
	CHECK(ParseRoute("/nowhere").kind == Route::Unknown);
	CHECK_EQ(ParseRoute("/add-site?url=https%3A%2F%2Fa.example").text, "https://a.example");
}

TEST(routes, error_mapping_of_spec_15)
{
	CHECK(MapHttpError(0, "").kind == ErrorKind::Network);
	CHECK(MapHttpError(401, "{\"error\":\"expired_token\"}").kind == ErrorKind::SignInAgain);
	CHECK(MapHttpError(403, "").kind == ErrorKind::Forbidden);
	CHECK(MapHttpError(404, "{\"error_message\":\"Not Found\"}").kind == ErrorKind::NotFound);
	CHECK(MapHttpError(404, "{\"code\":\"DISABLED\"}").kind == ErrorKind::Disabled);
	ApiError limited = MapHttpError(429, "", "17");
	CHECK(limited.kind == ErrorKind::RateLimited);
	CHECK_EQ(limited.retryAfter, 17);
	CHECK(MapHttpError(409, "").kind == ErrorKind::Conflict);
	ApiError server = MapHttpError(503, "", "", "req-1");
	CHECK(server.kind == ErrorKind::Server);
	CHECK_EQ(server.requestId, "req-1");
	ApiError field = MapHttpError(200, "{\"errors\":[{\"message\":\"Too long\",\"extensions\":"
		"{\"code\":\"BAD_USER_INPUT\",\"field\":\"title\"}}],\"data\":null}");
	CHECK(field.kind == ErrorKind::BadInput);
	CHECK_EQ(field.field, "title");
	CHECK_EQ(field.message, "Too long");
	CHECK(MapGraphQLErrors("{\"errors\":[{\"extensions\":{\"code\":\"CONFLICT\"}}]}").kind == ErrorKind::Conflict);
	CHECK(MapGraphQLErrors("{\"data\":{}}").kind == ErrorKind::None);
}

TEST(brand, tokens_and_contrast)
{
	Rgb primary, white{255, 255, 255}, dark{0x0E, 0x11, 0x16};
	CHECK(ParseHexColor("#F15A28", primary));
	CHECK_EQ(HexColor(DarkPrimary(primary)), "#F7A489");	// design/tokens.json color.dark.primary
	Json tokens = Json::Parse(check::ReadFixture("design/tokens.json"));
	CHECK_EQ(tokens["color"]["dark"]["primary"].Str("$value"), HexColor(DarkPrimary(primary)));
	for (const char* scheme : {"light", "dark"}) {
		const Json& colors = tokens["color"][scheme];
		Rgb background, text, secondary;
		CHECK(ParseHexColor(colors["background"].Str("$value"), background));
		CHECK(ParseHexColor(colors["textPrimary"].Str("$value"), text));
		CHECK(ParseHexColor(colors["textSecondary"].Str("$value"), secondary));
		CHECK(ContrastRatio(text, background) >= 4.5);
		CHECK(ContrastRatio(secondary, background) >= 4.5);
	}
	// The accent reaches 4.5:1 on light and dark panels, and 7:1 for high contrast.
	for (Rgb background : {white, dark, Rgb{216, 216, 216}, Rgb{51, 51, 51}}) {
		CHECK(ContrastRatio(AccentFor("#F15A28", background), background) >= 4.5);
		CHECK(ContrastRatio(AccentFor("#F15A28", background, true), background) >= 7.0);
		CHECK(ContrastRatio(AccentFor("#FFFF00", background), background) >= 4.5);
	}
	bool ok = false;
	EnsureContrast(Rgb{0x1F, 0x5F, 0xD6}, white, 4.5, &ok);
	CHECK(ok);
	CHECK(EnsureContrast(Rgb{0x1F, 0x5F, 0xD6}, white, 4.5) == (Rgb{0x1F, 0x5F, 0xD6}));
	CHECK(!ParseHexColor("#12345", primary));
}
