// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "services.h"
#include "apiclient.h"
#include "appcontext.h"
#include "authmanager.h"
#include "bookmarks.h"
#include "capabilities.h"
#include "contentlistmodel.h"
#include "draftstore.h"
#include "editsession.h"
#include "imageprovider.h"
#include "repository.h"
#include "richtextbridge.h"
#include "secretstore.h"
#include "sitemanager.h"
#include "uploadqueue.h"

#include <QJsonArray>
#include <QNetworkAccessManager>
#include <QQmlEngine>

namespace Exp {

Services Services::create(const AppConfig &config, const QString &appId, const QString &dataDir, const QString &cacheDir,
                          QObject *parent, SecretStore *secrets)
{
    Services s;
    s.nam = new QNetworkAccessManager(parent);
    s.nam->setAutoDeleteReplies(false);
    s.nam->setStrictTransportSecurityEnabled(true);
    s.app = new AppContext(config, appId, parent);
    s.sites = new SiteManager(config, s.nam, parent);
    s.secrets = secrets ? secrets : new SecretStore(appId, parent);
    s.auth = new AuthManager(s.sites, s.secrets, s.nam, config.urlScheme, parent);
    s.api = new ApiClient(s.sites, s.auth, s.nam, parent);
    s.repo = new Repository(s.sites, s.auth, s.api, cacheDir + QStringLiteral("/offline.sqlite"), parent);
    s.caps = new Capabilities(s.sites, s.auth, s.api, config, parent);
    s.drafts = new DraftStore(s.sites, dataDir, parent);
    s.bookmarks = new Bookmarks(s.sites, dataDir, parent);
    s.uploads = new UploadQueue(s.repo, parent);
    ContentListModel::s_repository = s.repo;
    EditSession::s_repository = s.repo;
    EditSession::s_drafts = s.drafts;
    EditSession::s_capabilities = s.caps;

    auto *auth = s.auth;
    s.app->oauthHandler = [auth](const QUrl &url) { return auth->handleCallback(url); };

    // Sign-out with the "account" set ends the server session too (spec 6).
    auto *caps = s.caps;
    auto *api = s.api;
    s.auth->revokeServerSession = [caps, api](const QString &siteId, std::function<void()> done) {
        if (!caps->hasSet(QStringLiteral("account"))) {
            done();
            return;
        }
        api->operation(siteId, "GET", QStringLiteral("/account/sessions"), {}, {}, [api, siteId, done](const Response &r) {
            QString current;
            for (const auto &i : r.json().value(QStringLiteral("items")).toArray()) {
                if (i.toObject().value(QStringLiteral("current")).toBool())
                    current = i.toObject().value(QStringLiteral("id")).toVariant().toString();
            }
            if (current.isEmpty()) {
                done();
                return;
            }
            api->operation(siteId, "DELETE", QStringLiteral("/account/sessions/") + current, {}, {}, [done](const Response &) { done(); });
        });
    };

    const Services copy = s;
    QObject::connect(s.repo, &Repository::onlineChanged, s.drafts, [copy] {
        if (copy.repo->online())
            copy.flushPendingSaves();
    });
    return s;
}

void Services::registerQml(QQmlEngine *engine) const
{
    static const char *uri = "org.exponential.app";
    qmlRegisterSingletonInstance(uri, 1, 0, "App", app);
    qmlRegisterSingletonInstance(uri, 1, 0, "Sites", sites);
    qmlRegisterSingletonInstance(uri, 1, 0, "Auth", auth);
    qmlRegisterSingletonInstance(uri, 1, 0, "Repo", repo);
    qmlRegisterSingletonInstance(uri, 1, 0, "Caps", caps);
    qmlRegisterSingletonInstance(uri, 1, 0, "Drafts", drafts);
    qmlRegisterSingletonInstance(uri, 1, 0, "Bookmarks", bookmarks);
    qmlRegisterSingletonInstance(uri, 1, 0, "Uploads", uploads);
    qmlRegisterType<ContentListModel>(uri, 1, 0, "ContentListModel");
    qmlRegisterType<EditSession>(uri, 1, 0, "EditSession");
    qmlRegisterType<RichTextBridge>(uri, 1, 0, "RichTextBridge");
    qmlRegisterUncreatableType<Query>(uri, 1, 0, "Query", QStringLiteral("returned by Repo"));
    engine->addImageProvider(QStringLiteral("exp"), new ImageProvider(repo));
}

void Services::flushPendingSaves() const
{
    for (const auto &d : drafts->pending()) {
        auto *session = new EditSession(drafts);
        const auto key = d.toMap().value(QStringLiteral("key")).toString();
        QObject::connect(session, &EditSession::stateChanged, session, [session] {
            if (session->loading() || session->busy() || session->property("started").toBool())
                return;
            session->setProperty("started", true);
            session->saveDraft();
        });
        QObject::connect(session, &EditSession::saved, session, &QObject::deleteLater);
        QObject::connect(session, &EditSession::failed, session, &QObject::deleteLater);
        session->restore(key);
    }
}

} // namespace Exp
