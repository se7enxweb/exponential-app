// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/appconfig.h"

#include <QObject>
#include <QString>

class QNetworkAccessManager;
class QQmlEngine;

namespace Exp {

class ApiClient;
class AppContext;
class AuthManager;
class Bookmarks;
class Capabilities;
class DraftStore;
class Repository;
class SecretStore;
class SiteManager;
class UploadQueue;

/** Everything QML uses, wired together once (the app and the QML tests). */
struct Services {
    QNetworkAccessManager *nam = nullptr;
    AppContext *app = nullptr;
    SiteManager *sites = nullptr;
    SecretStore *secrets = nullptr;
    AuthManager *auth = nullptr;
    ApiClient *api = nullptr;
    Repository *repo = nullptr;
    Capabilities *caps = nullptr;
    DraftStore *drafts = nullptr;
    Bookmarks *bookmarks = nullptr;
    UploadQueue *uploads = nullptr;

    /** secrets: the store to use (nullptr = the system wallet through QtKeychain). */
    static Services create(const AppConfig &config, const QString &appId, const QString &dataDir, const QString &cacheDir,
                           QObject *parent, SecretStore *secrets = nullptr);
    /** The QML module org.exponential.app and the image provider. */
    void registerQml(QQmlEngine *engine) const;
    /** Saves made offline are sent in order when the site answers again (spec 8). */
    void flushPendingSaves() const;
};

} // namespace Exp
