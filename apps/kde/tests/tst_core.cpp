// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "core/apierror.h"
#include "core/appconfig.h"
#include "core/colorscheme.h"
#include "core/contrast.h"
#include "core/oauth.h"
#include "core/pkce.h"
#include "core/routes.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QTest>
#include <QUrlQuery>

using namespace Exp;

class CoreTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    // --- PKCE (RFC 7636) ------------------------------------------------------------------------------------
    void pkceAppendixB()
    {
        // RFC 7636, appendix B
        QCOMPARE(Pkce::challengeS256(QStringLiteral("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")),
                 QStringLiteral("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"));
    }
    void pkceVerifierShape()
    {
        static const QRegularExpression pattern(QStringLiteral("^[A-Za-z0-9\\-._~]{43,128}$"));
        for (int len : {10, 43, 64, 128, 500}) {
            const auto v = Pkce::generateVerifier(len);
            QVERIFY2(pattern.match(v).hasMatch(), qPrintable(v));
            QCOMPARE(v.size(), qBound(43, len, 128));
        }
        QVERIFY(Pkce::generateVerifier() != Pkce::generateVerifier());
        const auto challenge = Pkce::challengeS256(Pkce::generateVerifier());
        QCOMPARE(challenge.size(), 43); // the kernel's S256_CHALLENGE_PATTERN
        QVERIFY(!challenge.contains(QLatin1Char('=')));
    }
    void pkceState()
    {
        const auto s = Pkce::generateState();
        QCOMPARE(s.size(), 43);
        QVERIFY(s != Pkce::generateState());
    }

    // --- OAuth ----------------------------------------------------------------------------------------------
    void authorizeUrl()
    {
        OAuth::Pending p{QStringLiteral("demo"), QStringLiteral("https://demo.exponential.earth"), QStringLiteral("exponential-app"),
                         QStringLiteral("earth.exponential.app:/oauth/callback"), QStringLiteral("st&te"),
                         QStringLiteral("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")};
        const auto url = OAuth::authorizeUrl(p);
        QCOMPARE(url.host(), QStringLiteral("demo.exponential.earth"));
        QCOMPARE(url.path(), QStringLiteral("/oauth/authorize"));
        const QUrlQuery q(url);
        QCOMPARE(q.queryItemValue(QStringLiteral("response_type")), QStringLiteral("code"));
        QCOMPARE(q.queryItemValue(QStringLiteral("client_id")), QStringLiteral("exponential-app"));
        QCOMPARE(q.queryItemValue(QStringLiteral("redirect_uri"), QUrl::FullyDecoded), QStringLiteral("earth.exponential.app:/oauth/callback"));
        QCOMPARE(q.queryItemValue(QStringLiteral("state"), QUrl::FullyDecoded), QStringLiteral("st&te"));
        QCOMPARE(q.queryItemValue(QStringLiteral("code_challenge")), QStringLiteral("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"));
        QCOMPARE(q.queryItemValue(QStringLiteral("code_challenge_method")), QStringLiteral("S256"));
        QVERIFY(url.toString(QUrl::FullyEncoded).contains(QStringLiteral("redirect_uri=earth.exponential.app%3A%2Foauth%2Fcallback")));
        // scope is always present, empty here (the consent page loops on kernels where it is missing)
        QVERIFY(q.hasQueryItem(QStringLiteral("scope")));
        QCOMPARE(q.queryItemValue(QStringLiteral("scope")), QString());
        QVERIFY(url.toString(QUrl::FullyEncoded).endsWith(QStringLiteral("&scope=")));
    }
    void parseCallback()
    {
        auto cb = OAuth::parseCallback(QUrl(QStringLiteral("earth.exponential.app:/oauth/callback?code=abc&state=xyz")));
        QVERIFY(cb);
        QCOMPARE(cb->code, QStringLiteral("abc"));
        QCOMPARE(cb->state, QStringLiteral("xyz"));
        QVERIFY(cb->error.isEmpty());
        cb = OAuth::parseCallback(QUrl(QStringLiteral("http://127.0.0.1:47913/oauth/callback?error=access_denied&state=xyz")));
        QVERIFY(cb);
        QCOMPARE(cb->error, QStringLiteral("access_denied"));
        cb = OAuth::parseCallback(QUrl(QStringLiteral("earth.exponential.app:/oauth/callback?state=xyz")));
        QCOMPARE(cb->error, QStringLiteral("invalid_request"));
        QVERIFY(!OAuth::parseCallback(QUrl(QStringLiteral("earth.exponential.app:/browse/2"))));
    }
    void tokenBodies()
    {
        OAuth::Pending p{QStringLiteral("demo"), QStringLiteral("https://x"), QStringLiteral("app id"), QStringLiteral("a:/oauth/callback"),
                         QStringLiteral("s"), QStringLiteral("v")};
        const QUrlQuery body(QString::fromLatin1(OAuth::authorizationCodeBody(p, QStringLiteral("c+1"))));
        QCOMPARE(body.queryItemValue(QStringLiteral("grant_type")), QStringLiteral("authorization_code"));
        QCOMPARE(body.queryItemValue(QStringLiteral("client_id"), QUrl::FullyDecoded), QStringLiteral("app id"));
        QCOMPARE(body.queryItemValue(QStringLiteral("code"), QUrl::FullyDecoded), QStringLiteral("c+1"));
        QCOMPARE(body.queryItemValue(QStringLiteral("code_verifier")), QStringLiteral("v"));
        QVERIFY(!body.hasQueryItem(QStringLiteral("client_secret"))); // a public client holds no secret
        const QUrlQuery refresh(QString::fromLatin1(OAuth::refreshBody(QStringLiteral("app"), QStringLiteral("r1"))));
        QCOMPARE(refresh.queryItemValue(QStringLiteral("grant_type")), QStringLiteral("refresh_token"));
        QCOMPARE(OAuth::tokenEndpoint(QStringLiteral("https://x")).toString(), QStringLiteral("https://x/api/auth/v1/oauth/token"));
    }
    void tokenAnswer()
    {
        const auto now = QDateTime(QDate(2026, 12, 16), QTime(12, 0), QTimeZone::UTC);
        auto a = OAuth::parseTokenAnswer(200, R"({"access_token":"a","refresh_token":"r","expires_in":3600})", now);
        QVERIFY(a.error.isEmpty());
        QCOMPARE(a.tokens.expiresAt, now.addSecs(3600));
        QVERIFY(!a.tokens.needsRefresh(now));
        QVERIFY(a.tokens.needsRefresh(now.addSecs(3541)));
        a = OAuth::parseTokenAnswer(400, R"({"error":"invalid_grant","error_description":"no"})");
        QCOMPARE(a.error, QStringLiteral("invalid_grant"));
        QCOMPARE(a.errorDescription, QStringLiteral("no"));
        a = OAuth::parseTokenAnswer(0, {});
        QCOMPARE(a.error, QStringLiteral("network"));
        OAuth::TokenSet t;
        t.accessToken = QStringLiteral("a");
        t.refreshToken = QStringLiteral("r");
        t.expiresAt = now;
        t.sessionId = QStringLiteral("s1");
        const auto back = OAuth::TokenSet::fromJson(t.toJson());
        QCOMPARE(back.accessToken, t.accessToken);
        QCOMPARE(back.expiresAt, t.expiresAt);
        QCOMPARE(back.sessionId, t.sessionId);
        OAuth::TokenSet key;
        key.accessToken = QStringLiteral("expk_x");
        key.isApiKey = true;
        QVERIFY(!key.needsRefresh());
    }

    // --- Routes (spec 3.3) ----------------------------------------------------------------------------------
    void routes_data()
    {
        QTest::addColumn<QString>("link");
        QTest::addColumn<QString>("screen");
        QTest::addColumn<QString>("param");
        QTest::addColumn<QString>("value");
        QTest::newRow("home") << "earth.exponential.app:/" << "home" << "" << "";
        QTest::newRow("site") << "earth.exponential.app:/s/demo" << "site" << "siteId" << "demo";
        QTest::newRow("browse") << "earth.exponential.app:/browse/12" << "browse" << "locationId" << "12";
        QTest::newRow("authority form") << "earth.exponential.app://browse/12" << "browse" << "locationId" << "12";
        QTest::newRow("content") << "earth.exponential.app:/content/57" << "content" << "contentId" << "57";
        QTest::newRow("location") << "/location/60" << "location" << "locationId" << "60";
        QTest::newRow("path") << "/path/about/company" << "path" << "path" << "/about/company";
        QTest::newRow("search") << "/search?q=release%20notes" << "search" << "q" << "release notes";
        QTest::newRow("saved") << "/saved" << "saved" << "" << "";
        QTest::newRow("drafts") << "/edit/drafts" << "drafts" << "" << "";
        QTest::newRow("new") << "/edit/new?parent=2&class=article" << "create" << "classIdentifier" << "article";
        QTest::newRow("edit") << "/edit/57/4?language=ger-DE" << "edit" << "language" << "ger-DE";
        QTest::newRow("versions") << "/edit/57/versions" << "versions" << "contentId" << "57";
        QTest::newRow("current") << "/edit/57/current?language=ger-DE" << "edit" << "version" << "0";
        QTest::newRow("locations") << "/edit/57/locations" << "locations" << "contentId" << "57";
        QTest::newRow("media") << "/edit/media" << "media" << "" << "";
        QTest::newRow("browse root") << "/browse" << "browse" << "" << "";
        QTest::newRow("signin") << "/signin" << "signin" << "" << "";
        QTest::newRow("admin") << "/admin" << "admin" << "" << "";
        QTest::newRow("admin cache") << "/admin/cache" << "cache" << "" << "";
        QTest::newRow("settings") << "/settings" << "settings" << "" << "";
        QTest::newRow("about") << "/about" << "about" << "" << "";
        QTest::newRow("oauth") << "earth.exponential.app:/oauth/callback?code=1" << "oauth" << "" << "";
        QTest::newRow("bad id") << "/browse/abc" << "" << "" << "";
        QTest::newRow("negative") << "/content/-4" << "" << "" << "";
        QTest::newRow("unknown") << "/nothing" << "" << "" << "";
        QTest::newRow("other scheme") << "https://example.org/browse/2" << "" << "" << "";
    }
    void routes()
    {
        QFETCH(QString, link);
        QFETCH(QString, screen);
        QFETCH(QString, param);
        QFETCH(QString, value);
        const auto r = Route::parse(link, QStringLiteral("earth.exponential.app"));
        QCOMPARE(r.screen, screen);
        if (!param.isEmpty())
            QCOMPARE(r.params.value(param).toString(), value);
        if (r.isValid() && screen != QStringLiteral("oauth")) {
            // the path form parses back to the same route
            const auto again = Route::parse(r.toPath());
            QCOMPARE(again.screen, r.screen);
        }
    }

    // --- Errors (spec 15) -----------------------------------------------------------------------------------
    void errors_data()
    {
        QTest::addColumn<int>("status");
        QTest::addColumn<QByteArray>("body");
        QTest::addColumn<QString>("kind");
        QTest::newRow("offline") << 0 << QByteArray() << "network";
        QTest::newRow("expired") << 401 << QByteArray(R"({"error":"expired_token"})") << "unauthorized";
        QTest::newRow("forbidden") << 403 << QByteArray(R"({"status":403,"code":"forbidden"})") << "forbidden";
        QTest::newRow("not found") << 404 << QByteArray(R"({"status":404,"code":"not_found"})") << "notFound";
        QTest::newRow("disabled") << 404 << QByteArray(R"({"status":404,"code":"DISABLED"})") << "disabled";
        QTest::newRow("conflict") << 409 << QByteArray() << "conflict";
        QTest::newRow("rate") << 429 << QByteArray() << "rateLimited";
        QTest::newRow("bad") << 400 << QByteArray(R"({"error":"invalid_request"})") << "badInput";
        QTest::newRow("server") << 503 << QByteArray(R"({"status":503,"requestId":"abc"})") << "server";
        QTest::newRow("ok") << 200 << QByteArray("{}") << "none";
        QTest::newRow("not modified") << 304 << QByteArray() << "none";
    }
    void errors()
    {
        QFETCH(int, status);
        QFETCH(QByteArray, body);
        QFETCH(QString, kind);
        QCOMPARE(ApiError::fromHttp(status, body, "rid", "7").kindName(), kind);
    }
    void errorDetails()
    {
        auto e = ApiError::fromHttp(429, {}, "rid-1", "12");
        QCOMPARE(e.retryAfter, 12);
        QCOMPARE(e.requestId, QStringLiteral("rid-1"));
        e = ApiError::fromHttp(500, R"({"requestId":"from-body"})");
        QCOMPARE(e.requestId, QStringLiteral("from-body"));
        const auto gql = QJsonDocument::fromJson(R"([{"message":"Title required","extensions":{"code":"BAD_USER_INPUT","field":"title"}}])").array();
        e = ApiError::fromGraphQL(gql);
        QCOMPARE(e.kindName(), QStringLiteral("badInput"));
        QCOMPARE(e.field, QStringLiteral("title"));
        QCOMPARE(e.detail, QStringLiteral("Title required"));
        static const char *const codes[][2] = {{"CONFLICT", "conflict"}, {"FORBIDDEN", "forbidden"}, {"NOT_FOUND", "notFound"},
                                               {"RATE_LIMITED", "rateLimited"}, {"DISABLED", "disabled"}, {"INTERNAL", "server"},
                                               {"UNAUTHENTICATED", "unauthorized"}, {"SOMETHING", "unknown"}};
        for (const auto &pair : codes) {
            QJsonObject ext;
            ext.insert(QStringLiteral("code"), QString::fromLatin1(pair[0]));
            QJsonObject err;
            err.insert(QStringLiteral("message"), QStringLiteral("m"));
            err.insert(QStringLiteral("extensions"), ext);
            QJsonArray arr;
            arr.append(err);
            QCOMPARE(ApiError::fromGraphQL(arr).kindName(), QString::fromLatin1(pair[1]));
        }
        QVERIFY(!ApiError::fromGraphQL({}).isError());
    }

    // --- White-label configuration (spec 14) ----------------------------------------------------------------
    void configRepository()
    {
        QFile f(QStringLiteral(SOURCE_DIR "/../../../config/app.config.json"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QStringList warnings;
        QString error;
        const auto c = AppConfig::fromJson(f.readAll(), &warnings, &error);
        QVERIFY2(error.isEmpty(), qPrintable(error));
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join(QLatin1Char('\n'))));
        QCOMPARE(c.name, QStringLiteral("Exponential"));
        QCOMPARE(c.urlScheme, QStringLiteral("earth.exponential.app"));
        QCOMPARE(c.schemeRedirectUri(), QStringLiteral("earth.exponential.app:/oauth/callback"));
        QCOMPARE(c.primary, QColor(QStringLiteral("#F15A28")));
        QCOMPARE(c.copyrightHolder, QStringLiteral("Exponential Foundation and 7x"));
        QCOMPARE(c.copyrightStartYear, 1998);
        QCOMPARE(c.forumUrl, QStringLiteral("https://share.exponential.earth"));
        QCOMPARE(c.docsUrl, QStringLiteral("https://doc.exponential.earth"));
        QCOMPARE(c.flutterWebUrl, QStringLiteral("https://se7enxweb.github.io/exponential-app/"));
        QCOMPARE(c.webAppUrl, QStringLiteral("https://se7enxweb.github.io/exponential-app/web/"));
        QCOMPARE(c.sites.size(), 1);
        QCOMPARE(c.sites.first().clientId, QStringLiteral("exponential-app"));
        QCOMPARE(c.defaultSite, QStringLiteral("demo"));
    }
    void configDefaultsAndUnknown()
    {
        QStringList warnings;
        // (one raw string per line: moc does not read raw strings that span lines)
        const QByteArray json = QByteArray(R"({"app":{"name":"Acme News","colour":"x"},"brand":{"primary":"red"},)")
            + R"("modes":{"admin":false},"sites":{"allowUserSites":false,"list":[)"
            + R"({"id":"acme","name":"Acme","baseUrl":"https://acme.example/"},)"
            + R"({"id":"Bad Id","name":"x","baseUrl":"https://x"},)"
            + R"({"id":"plain","name":"Plain","baseUrl":"http://insecure.example"}]},"extra":1})";
        const auto c = AppConfig::fromJson(json, &warnings);
        QCOMPARE(c.name, QStringLiteral("Acme News"));
        QCOMPARE(c.shortName, QStringLiteral("Acme News"));
        QCOMPARE(c.primary, QColor(QStringLiteral("#F15A28"))); // invalid color -> default
        QVERIFY(!c.adminMode);
        QVERIFY(c.editorMode);
        QVERIFY(!c.allowUserSites);
        QCOMPARE(c.sites.size(), 1); // bad id and http dropped
        QCOMPARE(c.sites.first().baseUrl, QStringLiteral("https://acme.example"));
        QCOMPARE(c.defaultSite, QStringLiteral("acme"));
        QCOMPARE(c.imageAlias, QStringLiteral("large"));
        QVERIFY(warnings.size() >= 4);
        QVERIFY(warnings.join(QLatin1Char(' ')).contains(QStringLiteral("extra")));
        QString error;
        AppConfig::fromJson("not json", nullptr, &error);
        QVERIFY(!error.isEmpty());
    }
    void normalizeUrl()
    {
        QCOMPARE(normalizeBaseUrl(QStringLiteral("demo.exponential.earth")), QStringLiteral("https://demo.exponential.earth"));
        QCOMPARE(normalizeBaseUrl(QStringLiteral(" https://Demo.Exponential.Earth/api/content/v1/ ")), QStringLiteral("https://demo.exponential.earth"));
        QCOMPARE(normalizeBaseUrl(QStringLiteral("https://x.example/site/?a=1#f")), QStringLiteral("https://x.example/site"));
        QCOMPARE(normalizeBaseUrl(QStringLiteral("http://x.example")), QString());
        QCOMPARE(normalizeBaseUrl(QStringLiteral("http://127.0.0.1:8080"), true), QStringLiteral("http://127.0.0.1:8080"));
        QCOMPARE(normalizeBaseUrl(QStringLiteral("ftp://x")), QString());
        QCOMPARE(normalizeBaseUrl(QString()), QString());
        QCOMPARE(siteIdFromUrl(QStringLiteral("https://www.example.com/de")), QStringLiteral("www-example-com-de"));
    }

    // --- Contrast and color schemes (spec 11) ---------------------------------------------------------------
    void contrastRatio()
    {
        QCOMPARE(qRound(Contrast::ratio(Qt::black, Qt::white) * 100), 2100);
        QCOMPARE(Contrast::ratio(Qt::white, Qt::white), 1.0);
        // the default brand passes on white as it is
        QCOMPARE(*Contrast::ensure(QColor(QStringLiteral("#1F5FD6")), Qt::white), QColor(QStringLiteral("#1F5FD6")));
        QVERIFY(Contrast::ratio(QColor(QStringLiteral("#F15A28")), Qt::white) < 4.5); // the orange needs the shift
    }
    void contrastShift_data()
    {
        QTest::addColumn<QString>("color");
        QTest::addColumn<QString>("background");
        for (const char *c : {"#FFD400", "#00FF00", "#1F5FD6", "#F15A28", "#FF00FF", "#777777", "#0E9F8F"}) {
            QTest::newRow(QByteArray(c).append(" on white").constData()) << QString::fromLatin1(c) << "#FFFFFF";
            QTest::newRow(QByteArray(c).append(" on dark").constData()) << QString::fromLatin1(c) << "#0E1116";
        }
    }
    void contrastShift()
    {
        QFETCH(QString, color);
        QFETCH(QString, background);
        const auto shifted = Contrast::ensure(QColor(color), QColor(background));
        QVERIFY(shifted);
        QVERIFY(Contrast::ratio(*shifted, QColor(background)) >= 4.5);
        // the hue is kept when the color has one
        if (QColor(color).hsvSaturation() > 40 && shifted->hsvSaturation() > 40)
            QVERIFY(qAbs(QColor(color).hsvHue() - shifted->hsvHue()) < 25 || qAbs(QColor(color).hsvHue() - shifted->hsvHue()) > 335);
    }
    void colorSchemes()
    {
        QFile f(QStringLiteral(SOURCE_DIR "/../../../design/tokens.json"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const auto tokens = f.readAll();
        for (auto v : {ColorScheme::Variant::Light, ColorScheme::Variant::Dark, ColorScheme::Variant::HighContrast}) {
            const auto p = ColorScheme::fromTokens(tokens, v, QColor(QStringLiteral("#F15A28")));
            QVERIFY(p.valid);
            // every text/background pair of the tokens reaches 4.5:1 (spec 11, 12)
            QVERIFY(Contrast::ratio(p.textPrimary, p.background) >= 4.5);
            QVERIFY(Contrast::ratio(p.textSecondary, p.background) >= 4.5);
            QVERIFY(Contrast::ratio(p.textPrimary, p.surface) >= 4.5);
            QVERIFY(Contrast::ratio(p.primary, p.background) >= (v == ColorScheme::Variant::HighContrast ? 7.0 : 4.5));
            QVERIFY(Contrast::ratio(p.textOnPrimary, p.primary) >= 4.5);
            QVERIFY(Contrast::ratio(p.danger, p.background) >= 4.5);
            QVERIFY(Contrast::ratio(p.success, p.background) >= 4.5);
            QVERIFY(Contrast::ratio(p.warning, p.background) >= 4.5);
            const auto scheme = ColorScheme::toKdeColorScheme(p, QStringLiteral("Test"));
            for (const auto group : {"[Colors:View]", "[Colors:Window]", "[Colors:Button]", "[Colors:Selection]", "[Colors:Header]",
                                     "[Colors:Tooltip]", "[Colors:Complementary]", "[General]"})
                QVERIFY2(scheme.contains(QLatin1String(group)), group);
        }
        // the brand orange is darkened on light and kept (or lightened) on dark, with its hue
        const auto orangeLight = ColorScheme::fromTokens(tokens, ColorScheme::Variant::Light, QColor(QStringLiteral("#F15A28")));
        const auto orangeDark = ColorScheme::fromTokens(tokens, ColorScheme::Variant::Dark, QColor(QStringLiteral("#F15A28")));
        QVERIFY(Contrast::ratio(orangeLight.primary, Qt::white) >= 4.5);
        QVERIFY(Contrast::ratio(orangeDark.primary, QColor(QStringLiteral("#0E1116"))) >= 4.5);
        QVERIFY(qAbs(orangeLight.primary.hsvHue() - QColor(QStringLiteral("#F15A28")).hsvHue()) < 20);
        // a white-label yellow is darkened on light
        const auto yellow = ColorScheme::fromTokens(tokens, ColorScheme::Variant::Light, QColor(QStringLiteral("#FFD400")));
        QVERIFY(yellow.valid && Contrast::ratio(yellow.primary, Qt::white) >= 4.5);
    }
};

QTEST_GUILESS_MAIN(CoreTest)
#include "tst_core.moc"
