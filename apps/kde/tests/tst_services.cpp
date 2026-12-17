// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The services against tests/mock_site.py: the generated content client, the offline store (ETag, 304, offline),
// paging, OAuth PKCE sign-in and refresh, capability discovery, the editor (create, save, DraftEditing fallback,
// publish, CONFLICT, field errors) and the upload queue.
#include "app/apiclient.h"
#include "app/authmanager.h"
#include "app/capabilities.h"
#include "app/contentlistmodel.h"
#include "app/draftstore.h"
#include "app/editsession.h"
#include "app/repository.h"
#include "app/secretstore.h"
#include "app/sitemanager.h"
#include "app/uploadqueue.h"
#include "core/appconfig.h"
#include "core/oauth.h"

#include <QFileInfo>
#include <QImage>
#include <QJsonObject>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QProcess>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>
#include <QUrlQuery>

using namespace Exp;

class ServicesTest : public QObject
{
    Q_OBJECT

    QProcess m_server;
    int m_port = 0;
    QString m_base;
    QTemporaryDir m_dir;
    QNetworkAccessManager *m_nam = nullptr;
    SiteManager *m_sites = nullptr;
    MemorySecretStore *m_secrets = nullptr;
    AuthManager *m_auth = nullptr;
    ApiClient *m_api = nullptr;
    Repository *m_repo = nullptr;
    DraftStore *m_drafts = nullptr;
    Capabilities *m_caps = nullptr;
    QUrl m_lastBrowserUrl;

    bool startServer(const QStringList &extra = {})
    {
        m_server.setProgram(QStringLiteral(PYTHON));
        m_server.setArguments(QStringList{QStringLiteral(MOCK_SITE), QString::number(m_port)} + extra);
        m_server.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        m_server.start();
        if (!m_server.waitForStarted(5000))
            return false;
        while (m_server.waitForReadyRead(5000)) {
            if (m_server.readAll().contains("ready"))
                return true;
        }
        return false;
    }

    void stopServer()
    {
        m_server.kill();
        m_server.waitForFinished(3000);
    }

    static void waitFor(const std::function<bool()> &cond, int ms = 8000)
    {
        QTRY_VERIFY_WITH_TIMEOUT(cond(), ms);
    }

    void signIn()
    {
        if (m_auth->signedIn())
            return;
        m_lastBrowserUrl.clear();
        m_auth->signIn(); // discovery first, then the browser
        QTRY_VERIFY_WITH_TIMEOUT(m_lastBrowserUrl.isValid(), 8000);
        const QUrlQuery q(m_lastBrowserUrl);
        // the site would show its login page; the test registers the code the site would issue
        QNetworkRequest req(QUrl(m_base + QStringLiteral("/__code")));
        req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        auto *reply = m_nam->post(req, QJsonDocument(QJsonObject{{QStringLiteral("code"), QStringLiteral("good-code")},
                                                                 {QStringLiteral("challenge"), q.queryItemValue(QStringLiteral("code_challenge"))}})
                                           .toJson());
        QTRY_VERIFY(reply->isFinished());
        reply->deleteLater();
        QSignalSpy signedIn(m_auth, &AuthManager::signedInTo);
        QVERIFY(m_auth->handleCallback(QUrl(QStringLiteral("earth.exponential.app:/oauth/callback?code=good-code&state=")
                                            + QString::fromLatin1(QUrl::toPercentEncoding(q.queryItemValue(QStringLiteral("state"), QUrl::FullyDecoded))))));
        QVERIFY(signedIn.wait(8000) || m_auth->signedIn());
        QVERIFY(m_auth->signedIn());
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        QCoreApplication::setOrganizationName(QStringLiteral("ExponentialTest"));
        QCoreApplication::setApplicationName(QStringLiteral("services-test"));
        QSettings().clear();
        m_port = 20000 + int(QCoreApplication::applicationPid() % 20000);
        m_base = QStringLiteral("http://127.0.0.1:%1").arg(m_port);
        QVERIFY(startServer());

        AppConfig config;
        SiteEntry site;
        site.id = QStringLiteral("mock");
        site.name = QStringLiteral("Mock");
        site.baseUrl = m_base;
        site.clientId = QStringLiteral("exponential-app");
        site.siteaccess = QStringLiteral("site");
        site.fromConfig = true;
        config.sites = {site};
        config.defaultSite = site.id;

        m_nam = new QNetworkAccessManager(this);
        m_nam->setAutoDeleteReplies(false);
        m_sites = new SiteManager(config, m_nam, this);
        m_sites->setAllowInsecure(true);
        m_sites->setCurrentSiteId(QStringLiteral("mock"));
        m_secrets = new MemorySecretStore(QStringLiteral("test"), this);
        m_auth = new AuthManager(m_sites, m_secrets, m_nam, config.urlScheme, this);
        m_auth->openBrowser = [this](const QUrl &url) {
            m_lastBrowserUrl = url;
            return true;
        };
        m_api = new ApiClient(m_sites, m_auth, m_nam, this);
        m_repo = new Repository(m_sites, m_auth, m_api, m_dir.filePath(QStringLiteral("offline.sqlite")), this);
        m_drafts = new DraftStore(m_sites, m_dir.path(), this);
        m_caps = new Capabilities(m_sites, m_auth, m_api, config, this);
        ContentListModel::s_repository = m_repo;
        EditSession::s_repository = m_repo;
        EditSession::s_drafts = m_drafts;
        EditSession::s_capabilities = m_caps;
    }

    void cleanupTestCase()
    {
        stopServer();
    }

    void graphqlDocuments()
    {
        for (const auto &name : {"Session", "ContentVersion", "CreateContent", "UpdateContent", "UpdateDraft", "PublishDraft",
                                 "DiscardDraft", "UploadImage", "AddLocation"}) {
            const auto doc = ApiClient::document(QString::fromLatin1(name));
            QVERIFY2(!doc.isEmpty(), name);
            QVERIFY2(doc.contains(QString::fromLatin1(name)), name);
        }
        QVERIFY(!ApiClient::document(QStringLiteral("CreateContent")).contains(QStringLiteral("UpdateContent")));
    }

    void siteCheck()
    {
        QSignalSpy checked(m_sites, &SiteManager::checked);
        m_sites->check(m_base);
        QTRY_COMPARE(checked.size(), 1);
        auto r = checked.takeFirst().at(0).toMap();
        QCOMPARE(r.value(QStringLiteral("problem")).toString(), QStringLiteral("duplicate"));

        m_sites->check(m_base + QStringLiteral("/other"));
        QVERIFY(checked.wait(8000));
        r = checked.takeFirst().at(0).toMap();
        QVERIFY(r.value(QStringLiteral("ok")).toBool());
        QCOMPARE(r.value(QStringLiteral("kernel")).toString(), QStringLiteral("6.0.15stable"));
        QCOMPARE(r.value(QStringLiteral("name")).toString(), QStringLiteral("Exponential Demo"));

        m_sites->check(QStringLiteral("http://127.0.0.1:1"));
        QVERIFY(checked.wait(20000));
        QCOMPARE(checked.takeFirst().at(0).toMap().value(QStringLiteral("problem")).toString(), QStringLiteral("unreachable"));

        m_sites->check(QStringLiteral("ftp://nope"));
        QCOMPARE(checked.takeFirst().at(0).toMap().value(QStringLiteral("problem")).toString(), QStringLiteral("invalidUrl"));
    }

    void generatedClientAndEtag()
    {
        // first read: from the network, stored with its ETag
        std::unique_ptr<Query> q(m_repo->location(2));
        QTRY_VERIFY_WITH_TIMEOUT(!q->loading(), 8000);
        QVERIFY(!q->hasError());
        QCOMPARE(q->data().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Exponential Demo"));
        QVERIFY(!q->stale());
        // second read: the stored answer at once (stale), then 304 Not Modified
        std::unique_ptr<Query> again(m_repo->location(2));
        QVERIFY(again->hasData());
        QVERIFY(again->stale());
        QTRY_VERIFY_WITH_TIMEOUT(!again->loading(), 8000);
        QVERIFY(!again->stale());
        QVERIFY(!again->hasError());
        QCOMPARE(again->data().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Exponential Demo"));
        // the siteaccess header went along
        auto *reply = m_nam->get(QNetworkRequest(QUrl(m_base + QStringLiteral("/__requests"))));
        QTRY_VERIFY(reply->isFinished());
        const auto log = QJsonDocument::fromJson(reply->readAll()).array();
        reply->deleteLater();
        bool sawSiteaccess = false;
        for (const auto &r : log)
            sawSiteaccess |= r.toArray().at(3).toString() == QStringLiteral("site");
        QVERIFY(sawSiteaccess);
    }

    void notFound()
    {
        std::unique_ptr<Query> q(m_repo->resolve(QStringLiteral("/missing")));
        QTRY_VERIFY_WITH_TIMEOUT(!q->loading(), 8000);
        QVERIFY(q->hasError());
        QCOMPARE(q->error().value(QStringLiteral("kind")).toString(), QStringLiteral("notFound"));
    }

    void classes()
    {
        QTRY_VERIFY_WITH_TIMEOUT(m_repo->isContainer(QStringLiteral("folder")), 8000);
        QVERIFY(!m_repo->isContainer(QStringLiteral("article")));
    }

    void childrenPaging()
    {
        ContentListModel model;
        model.setLocationId(2);
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading() && model.rowCount() > 0, 8000);
        QCOMPARE(model.rowCount(), 25);
        QCOMPARE(model.total(), 30);
        QVERIFY(model.canFetchMore({}));
        QCOMPARE(model.data(model.index(0), ContentListModel::NameRole).toString(), QStringLiteral("Getting started"));
        QVERIFY(model.data(model.index(0), ContentListModel::ContainerRole).toBool());
        QVERIFY(model.data(model.index(7), ContentListModel::HiddenRole).toBool());
        QVERIFY(model.data(model.index(1), ContentListModel::ThumbnailRole).toString().startsWith(QStringLiteral("image://exp/")));
        model.fetchMore({});
        QTRY_VERIFY_WITH_TIMEOUT(model.rowCount() == 30 && !model.loading(), 8000);
        QVERIFY(!model.canFetchMore({}));
    }

    void listRevalidation()
    {
        // A stored list is sent with If-None-Match and answered 304 (exponential-core 1.1: lists revalidate too)
        ContentListModel again;
        again.setLocationId(2);
        QTRY_VERIFY_WITH_TIMEOUT(!again.loading() && again.rowCount() == 25 && !again.stale(), 8000);
        auto *reply = m_nam->get(QNetworkRequest(QUrl(m_base + QStringLiteral("/__requests"))));
        QTRY_VERIFY(reply->isFinished());
        const auto log = QJsonDocument::fromJson(reply->readAll()).array();
        reply->deleteLater();
        QString sent;
        for (const auto &entry : log) {
            const auto e = entry.toArray();
            if (e.at(0).toString() == QStringLiteral("GET") && e.at(1).toString().contains(QStringLiteral("/locations/2/children"))
                && !e.at(1).toString().contains(QStringLiteral("offset=25")))
                sent = e.at(4).toString(); // the last one wins
        }
        QCOMPARE(sent, QStringLiteral("\"children-0-25\""));
    }

    void search()
    {
        ContentListModel model;
        model.setMode(QStringLiteral("search"));
        model.setSearchText(QStringLiteral("r")); // under 2 characters: nothing
        QTest::qWait(400);
        QCOMPARE(model.rowCount(), 0);
        model.setSearchText(QStringLiteral("release"));
        QTRY_VERIFY_WITH_TIMEOUT(model.rowCount() == 1 && !model.loading(), 8000);
        QCOMPARE(model.data(model.index(0), ContentListModel::NameRole).toString(), QStringLiteral("Release notes 6.0.15"));
        // what was listed is searchable offline
        QVERIFY(!m_repo->localSearch(QStringLiteral("release")).isEmpty());
    }

    void images()
    {
        QByteArray bytes;
        bool done = false;
        m_repo->fetchImage(m_base + QStringLiteral("/var/storage/images/hero_large.png"), [&](const QByteArray &b) {
            bytes = b;
            done = true;
        });
        QTRY_VERIFY_WITH_TIMEOUT(done, 8000);
        QVERIFY(!QImage::fromData(bytes).isNull());
        done = false;
        m_repo->fetchImage(m_base + QStringLiteral("/var/storage/images/hero_large.png"), [&](const QByteArray &b) {
            bytes = b;
            done = true;
        });
        QVERIFY(done); // second time: from the store, synchronously
    }

    void capabilitiesAnonymous()
    {
        m_caps->refresh();
        QTRY_VERIFY_WITH_TIMEOUT(m_caps->ready() && !m_caps->loading(), 8000);
        QVERIFY(m_caps->graphql());
        QVERIFY(m_caps->hasSet(QStringLiteral("health")));
        QCOMPARE(m_caps->rootLocationId(), 2);
        QVERIFY(m_caps->readerAvailable());
        QVERIFY(!m_caps->editorAvailable()); // not signed in
        QVERIFY(!m_caps->adminAvailable());
        QVERIFY(m_caps->diagnosticSummary().contains(QStringLiteral("6.0.15")));
        QVERIFY(!m_caps->diagnosticSummary().contains(QStringLiteral("access-")));
    }

    void signInStateMismatch()
    {
        QSignalSpy failed(m_auth, &AuthManager::signInFailed);
        m_auth->signIn();
        QTRY_VERIFY_WITH_TIMEOUT(m_auth->waitingForBrowser(), 8000);
        QVERIFY(m_auth->handleCallback(QUrl(QStringLiteral("earth.exponential.app:/oauth/callback?code=x&state=forged"))));
        QCOMPARE(failed.size(), 1);
        QCOMPARE(failed.first().at(0).toString(), QStringLiteral("stateMismatch"));
        QVERIFY(!m_auth->signedIn());
        m_auth->cancelSignIn();
        QVERIFY(!m_auth->waitingForBrowser());
    }

    void discoveryDocument()
    {
        // RFC 8414 metadata: the authorize page and the token end point come from it (kernel guide oauth-for-apps.md)
        const auto meta = OAuth::ServerMetadata::fromJson(
            R"({"issuer":"https://s.example","authorization_endpoint":"https://s.example/oauth/authorize","token_endpoint":"https://s.example/api/auth/v1/oauth/token","code_challenge_methods_supported":["S256"],"exp_loopback_redirect_any_port":true,"exp_refresh_token_rotation":true})",
            QStringLiteral("https://s.example"));
        QVERIFY(meta.found);
        QVERIFY(meta.loopbackAnyPort);
        QVERIFY(meta.refreshTokenRotation);
        // endpoints that are not https are refused (defaults stay)
        QVERIFY(!OAuth::ServerMetadata::fromJson(R"({"authorization_endpoint":"http://evil.example/a","token_endpoint":"http://evil.example/t"})",
                                                 QStringLiteral("https://s.example")).found);
        QCOMPARE(OAuth::metadataUrls(QStringLiteral("https://s.example/de")).first().toString(),
                 QStringLiteral("https://s.example/.well-known/oauth-authorization-server"));
    }

    void loopbackAnyPort()
    {
        // the site matches loopback redirects on any port: the system chooses the port, the token request repeats it
        m_sites->update(QStringLiteral("mock"), {{QStringLiteral("loopback"), true}});
        m_auth->signIn();
        QTRY_VERIFY_WITH_TIMEOUT(m_lastBrowserUrl.isValid() && m_auth->waitingForBrowser(), 8000);
        const QUrlQuery q(m_lastBrowserUrl);
        QCOMPARE(m_lastBrowserUrl.path(), QStringLiteral("/oauth/authorize"));
        const QUrl redirect(q.queryItemValue(QStringLiteral("redirect_uri"), QUrl::FullyDecoded));
        QCOMPARE(redirect.host(), QStringLiteral("127.0.0.1"));
        QVERIFY(redirect.port() > 0);
        QVERIFY(redirect.port() != 47913);
        // the browser comes back to the loopback with a code the site issued
        QNetworkRequest reg(QUrl(m_base + QStringLiteral("/__code")));
        reg.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        auto *r1 = m_nam->post(reg, QJsonDocument(QJsonObject{{QStringLiteral("code"), QStringLiteral("loop-code")},
                                                              {QStringLiteral("challenge"), q.queryItemValue(QStringLiteral("code_challenge"))}}).toJson());
        QTRY_VERIFY(r1->isFinished());
        r1->deleteLater();
        QUrl back = redirect;
        back.setQuery(QStringLiteral("code=loop-code&state=") + QString::fromLatin1(QUrl::toPercentEncoding(q.queryItemValue(QStringLiteral("state"), QUrl::FullyDecoded))));
        auto *r2 = m_nam->get(QNetworkRequest(back));
        QTRY_VERIFY_WITH_TIMEOUT(r2->isFinished(), 8000);
        QCOMPARE(r2->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), 200);
        r2->deleteLater();
        QTRY_VERIFY_WITH_TIMEOUT(m_auth->signedIn(), 8000);
        auto *st = m_nam->get(QNetworkRequest(QUrl(m_base + QStringLiteral("/__state"))));
        QTRY_VERIFY(st->isFinished());
        QCOMPARE(QJsonDocument::fromJson(st->readAll()).object().value(QStringLiteral("last_redirect")).toString(), redirect.toString());
        st->deleteLater();
        // back to the custom scheme for the rest of the tests
        m_auth->signOut();
        QTRY_VERIFY(!m_auth->signedIn());
        m_sites->update(QStringLiteral("mock"), {{QStringLiteral("loopback"), false}});
        m_lastBrowserUrl.clear();
    }

    void signInPkce()
    {
        m_sites->update(QStringLiteral("mock"), {{QStringLiteral("loopback"), false}}); // the custom scheme
        signIn();
        const QUrlQuery q(m_lastBrowserUrl);
        QCOMPARE(q.queryItemValue(QStringLiteral("code_challenge_method")), QStringLiteral("S256"));
        QCOMPARE(q.queryItemValue(QStringLiteral("redirect_uri"), QUrl::FullyDecoded), QStringLiteral("earth.exponential.app:/oauth/callback"));
        // the token is only in the secret store
        const auto stored = m_secrets->values.value(SecretStore::tokenKey(QStringLiteral("mock")));
        QVERIFY(stored.contains("access-1"));
        QVERIFY(!QSettings().allKeys().join(QLatin1Char(' ')).contains(QStringLiteral("access")));
        // capabilities follow the sign-in: access.check answers yes for content/create
        QTRY_VERIFY_WITH_TIMEOUT(m_caps->ready() && !m_caps->loading() && m_caps->editorAvailable(), 8000);
        QVERIFY(m_caps->adminAvailable());
        QCOMPARE(m_caps->accessFor(QStringLiteral("user/read")), QStringLiteral("no"));
        // editorial/capabilities: DraftEditing is known, no trial and error (the stand-in site has it off)
        QTRY_COMPARE_WITH_TIMEOUT(m_caps->draftEditing(), 0, 8000);
        QCOMPARE(m_caps->maxUploadSize(), 10LL * 1024 * 1024);
    }

    void refreshAfter401()
    {
        QString fresh;
        bool done = false;
        m_auth->handleUnauthorized(QStringLiteral("mock"), [&](const QString &t) {
            fresh = t;
            done = true;
        });
        QTRY_VERIFY_WITH_TIMEOUT(done, 8000);
        QVERIFY(fresh.startsWith(QStringLiteral("access-")));
        const auto stored = OAuth::TokenSet::fromJson(m_secrets->values.value(SecretStore::tokenKey(QStringLiteral("mock"))));
        QVERIFY(stored.refreshToken != QStringLiteral("refresh-1")); // rotated: only the newest is kept
        QVERIFY(stored.tokenEndpoint.endsWith(QStringLiteral("/api/auth/v1/oauth/token")));
    }

    void refreshTokenReuseRevokes()
    {
        // A used-up refresh token revokes the sign-in on the server; the app signs out and says why.
        const auto key = SecretStore::tokenKey(QStringLiteral("mock"));
        const auto saved = m_secrets->values.value(key);
        auto old = OAuth::TokenSet::fromJson(saved);
        old.refreshToken = QStringLiteral("refresh-1"); // the one rotated away before
        old.expiresAt = QDateTime::currentDateTimeUtc();
        m_secrets->values.insert(key, old.toJson());
        AuthManager other(m_sites, m_secrets, m_nam, QStringLiteral("earth.exponential.app"));
        QSignalSpy failed(&other, &AuthManager::signInFailed);
        bool done = false;
        other.withToken(QStringLiteral("mock"), [&](const QString &) { done = true; });
        QTRY_VERIFY_WITH_TIMEOUT(done, 8000);
        QVERIFY(!other.hasSession(QStringLiteral("mock")));
        QCOMPARE(failed.size(), 1);
        QCOMPARE(failed.first().at(0).toString(), QStringLiteral("revoked"));
        m_secrets->values.insert(key, saved); // the main session goes on
    }

    void editorCreateAndPublish()
    {
        EditSession s;
        s.create(2, QStringLiteral("article"), QStringLiteral("eng-GB"));
        QTRY_VERIFY_WITH_TIMEOUT(!s.loading(), 8000);
        QVERIFY(s.rowCount() >= 9);
        for (int i = 0; i < s.rowCount(); ++i)
            QVERIFY(s.data(s.index(i), EditSession::EditorRole).toString() != QStringLiteral("hidden")); // ezuser never shown
        // required title: refused locally
        QSignalSpy saved(&s, &EditSession::saved);
        s.saveDraft();
        QCOMPARE(s.invalidCount(), 1);
        QCOMPARE(s.data(s.index(0), EditSession::ErrorRole).toString(), QStringLiteral("required"));
        // the server's BAD_USER_INPUT lands at the field
        QSignalSpy failed(&s, &EditSession::failed);
        s.setValue(0, QStringLiteral("REJECT"));
        s.saveDraft();
        QVERIFY(failed.wait(8000));
        // editorialContentCreate answers a problem document (no field name): the message is shown for the form
        QCOMPARE(failed.first().at(0).toMap().value(QStringLiteral("kind")).toString(), QStringLiteral("badInput"));
        QCOMPARE(failed.first().at(0).toMap().value(QStringLiteral("detail")).toString(), QStringLiteral("The title is required."));
        // a real title: created as a draft, then published
        s.setValue(0, QStringLiteral("Written in the app"));
        s.saveDraft();
        QVERIFY(saved.wait(8000));
        QVERIFY(s.contentId() > 1000);
        QCOMPARE(s.version(), 1);
        QVERIFY(!s.dirty());
        QCOMPARE(m_drafts->get(s.draftKey()).value(QStringLiteral("name")).toString(), QStringLiteral("Written in the app"));
        QSignalSpy published(&s, &EditSession::published);
        s.publish();
        QVERIFY(published.wait(8000));
        QCOMPARE(published.first().at(0).toString(), QStringLiteral("PUBLISHED"));
        QVERIFY(m_drafts->get(s.draftKey()).isEmpty()); // a published draft leaves My drafts
    }

    void editorExistingWithoutDraftEditing()
    {
        EditSession s;
        s.open(57, 0, QStringLiteral("eng-GB"));
        QTRY_VERIFY_WITH_TIMEOUT(!s.loading(), 8000);
        QCOMPARE(s.classIdentifier(), QStringLiteral("article"));
        QCOMPARE(s.locationId(), 60);
        int title = -1, comments = -1, tags = -1, category = -1, author = -1;
        for (int i = 0; i < s.rowCount(); ++i) {
            const auto id = s.data(s.index(i), EditSession::IdentifierRole).toString();
            if (id == QStringLiteral("title")) title = i;
            if (id == QStringLiteral("show_comments")) comments = i;
            if (id == QStringLiteral("tags")) tags = i;
            if (id == QStringLiteral("category")) category = i;
            if (id == QStringLiteral("author")) author = i;
        }
        QCOMPARE(s.value(title).toString(), QStringLiteral("Getting started"));
        QCOMPARE(s.value(comments).toBool(), true);
        QCOMPARE(s.value(tags).toStringList(), (QStringList{QStringLiteral("api"), QStringLiteral("start")}));
        QCOMPARE(s.value(category).toList().size(), 1);
        QCOMPARE(s.data(s.index(author), EditSession::EditorRole).toString(), QStringLiteral("generic")); // Extended: L on Linux
        QCOMPARE(s.data(s.index(author), EditSession::StoredRole).toString(), QStringLiteral("Erika|erika@example.com|0"));

        QSignalSpy saved(&s, &EditSession::saved);
        s.setValue(title, QStringLiteral("Getting started, again"));
        s.saveDraft();
        QVERIFY(saved.wait(8000));
        QCOMPARE(s.version(), 4); // updateContent(publish:false): a new draft version
        s.setValue(title, QStringLiteral("Getting started, third"));
        s.saveDraft(); // updateDraft is not in the schema without DraftEditing: falls back to a new draft
        QVERIFY(saved.wait(8000));
        QCOMPARE(s.version(), 5);
        QVERIFY(s.canDiscardOnServer()); // editorialDraftsDiscard works without DraftEditing

        QSignalSpy published(&s, &EditSession::published);
        s.publish();
        QVERIFY(published.wait(8000));
        QCOMPARE(published.first().at(1).toInt(), 60);
    }

    void editorConflict()
    {
        // The form was read when version 3 was published; version 5 is published now.
        EditSession s;
        s.open(57, 0, QStringLiteral("eng-GB"));
        QTRY_VERIFY_WITH_TIMEOUT(!s.loading(), 8000);
        s.setValue(0, QStringLiteral("Late edit"));
        QSignalSpy conflict(&s, &EditSession::conflict);
        QSignalSpy failed(&s, &EditSession::failed);
        s.publish();
        QTRY_VERIFY_WITH_TIMEOUT(conflict.size() + failed.size() > 0, 8000);
        if (!failed.isEmpty())
            QFAIL(QJsonDocument(QJsonObject::fromVariantMap(failed.first().at(0).toMap())).toJson().constData());
        QVERIFY(!s.busy());
        QSignalSpy published(&s, &EditSession::published);
        s.publish(true); // "Publish anyway"
        QVERIFY(published.wait(8000));
    }

    void fieldUploadThroughMedia()
    {
        // A file field of a draft: media upload sign -> PUT (no key) -> commit with the alt text (closes G10)
        QImage img(16, 16, QImage::Format_RGB32);
        img.fill(Qt::red);
        const auto path = m_dir.filePath(QStringLiteral("field.png"));
        QVERIFY(img.save(path));
        EditSession s;
        s.open(57, 0, QStringLiteral("eng-GB"));
        QTRY_VERIFY_WITH_TIMEOUT(!s.loading(), 8000);
        int image = -1;
        for (int i = 0; i < s.rowCount(); ++i)
            if (s.data(s.index(i), EditSession::IdentifierRole).toString() == QStringLiteral("image"))
                image = i;
        QVERIFY(image >= 0);
        s.setFile(image, {{QStringLiteral("path"), path}, {QStringLiteral("name"), QStringLiteral("field.png")}, {QStringLiteral("alt"), QStringLiteral("A red square")}});
        QSignalSpy saved(&s, &EditSession::saved);
        QSignalSpy failed(&s, &EditSession::failed);
        s.saveDraft();
        QTRY_VERIFY_WITH_TIMEOUT(saved.size() + failed.size() > 0, 8000);
        QVERIFY2(failed.isEmpty(), failed.isEmpty() ? "" : QJsonDocument(QJsonObject::fromVariantMap(failed.first().at(0).toMap())).toJson().constData());
        QVERIFY(s.version() > 0);
        auto *st = m_nam->get(QNetworkRequest(QUrl(m_base + QStringLiteral("/__state"))));
        QTRY_VERIFY(st->isFinished());
        const auto uploads = QJsonDocument::fromJson(st->readAll()).object().value(QStringLiteral("uploads")).toObject();
        st->deleteLater();
        QCOMPARE(uploads.size(), 1);
        const auto up = uploads.begin().value().toObject();
        QCOMPARE(up.value(QStringLiteral("state")).toString(), QStringLiteral("committed"));
        QCOMPARE(up.value(QStringLiteral("text")).toString(), QStringLiteral("A red square"));
        QCOMPARE(up.value(QStringLiteral("bytes")).toInt(), int(QFileInfo(path).size()));
        QCOMPARE(up.value(QStringLiteral("meta")).toObject().value(QStringLiteral("attribute")).toString(), QStringLiteral("image"));
        s.discard();
    }

    void myDrafts()
    {
        // G3: the drafts of the user across objects (editorial/my-drafts)
        std::unique_ptr<Query> q(m_repo->operation(QStringLiteral("GET"), QStringLiteral("/editorial/my-drafts")));
        QTRY_VERIFY_WITH_TIMEOUT(!q->loading(), 8000);
        QVERIFY(!q->hasError());
        QVERIFY(q->data().toMap().contains(QStringLiteral("items")));
    }

    void autosaveRestores()
    {
        QString key;
        {
            EditSession s;
            s.create(2, QStringLiteral("article"), QStringLiteral("eng-GB"));
            QTRY_VERIFY_WITH_TIMEOUT(!s.loading(), 8000);
            s.setValue(0, QStringLiteral("Unsaved typing"));
            key = s.draftKey();
        } // closed without saving: the form is kept locally
        QCOMPARE(m_drafts->get(key).value(QStringLiteral("values")).toMap().value(QStringLiteral("title")).toString(),
                 QStringLiteral("Unsaved typing"));
        EditSession restored;
        restored.restore(key);
        QTRY_VERIFY_WITH_TIMEOUT(!restored.loading(), 8000);
        QVERIFY(restored.restored());
        QCOMPARE(restored.value(0).toString(), QStringLiteral("Unsaved typing"));
        restored.discard();
        QVERIFY(m_drafts->get(key).isEmpty());
    }

    void uploadQueue()
    {
        QImage img(8, 8, QImage::Format_RGB32);
        img.fill(Qt::blue);
        const auto path = m_dir.filePath(QStringLiteral("photo.png"));
        QVERIFY(img.save(path));
        UploadQueue queue(m_repo);
        QSignalSpy uploaded(&queue, &UploadQueue::uploaded);
        queue.enqueue({QVariantMap{{QStringLiteral("path"), path}, {QStringLiteral("alt"), QStringLiteral("A blue square")}}}, 51, QString());
        QVERIFY(uploaded.wait(8000));
        QCOMPARE(uploaded.first().at(1).toInt(), 778);
        QCOMPARE(queue.data(queue.index(0), UploadQueue::StateRole).toString(), QStringLiteral("done"));
        queue.clearFinished();
        QCOMPARE(queue.rowCount(), 0);
    }

    void featureSets()
    {
        std::unique_ptr<Query> status(m_repo->operation(QStringLiteral("GET"), QStringLiteral("/health/status")));
        QTRY_VERIFY_WITH_TIMEOUT(!status->loading(), 8000);
        QCOMPARE(status->data().toMap().value(QStringLiteral("status")).toString(), QStringLiteral("ok"));
        std::unique_ptr<Query> inbox(m_repo->operation(QStringLiteral("GET"), QStringLiteral("/editorial/inbox")));
        QTRY_VERIFY_WITH_TIMEOUT(!inbox->loading(), 8000);
        QCOMPARE(inbox->error().value(QStringLiteral("kind")).toString(), QStringLiteral("disabled"));
        std::unique_ptr<Query> purge(m_repo->operation(QStringLiteral("POST"), QStringLiteral("/cache/purge"), {},
                                                       {{QStringLiteral("tags"), QStringList{QStringLiteral("node-2")}}, {QStringLiteral("dryRun"), true}}));
        QTRY_VERIFY_WITH_TIMEOUT(!purge->loading(), 8000);
        QCOMPARE(purge->data().toMap().value(QStringLiteral("purged")).toStringList(), QStringList{QStringLiteral("node-2")});
    }

    void pinAndOffline()
    {
        m_repo->setPinned(2, true);
        QTRY_VERIFY_WITH_TIMEOUT(m_repo->isPinned(2), 8000);
        QTRY_VERIFY_WITH_TIMEOUT(!m_repo->pinnedItems().isEmpty(), 8000);

        stopServer();
        std::unique_ptr<Query> q(m_repo->location(2));
        QVERIFY(q->hasData()); // at once, from the store
        QTRY_VERIFY_WITH_TIMEOUT(!q->loading(), 15000);
        QVERIFY(q->offline());
        QVERIFY(!q->hasError());
        QVERIFY(!m_repo->online());

        ContentListModel children;
        children.setLocationId(2);
        QTRY_VERIFY_WITH_TIMEOUT(!children.loading(), 15000);
        QCOMPARE(children.rowCount(), 25); // the stored first page
        QVERIFY(children.offline());
    }

    void signOutPurgesPrivate()
    {
        QVERIFY(m_repo->offlineBytes() > 0);
        const auto before = m_repo->offlineBytes();
        m_auth->signOut();
        QVERIFY(!m_auth->signedIn());
        QVERIFY(m_secrets->values.isEmpty());
        QVERIFY(m_repo->offlineBytes() < before); // everything read with the token is gone
    }
};

QTEST_GUILESS_MAIN(ServicesTest)
#include "tst_services.moc"
