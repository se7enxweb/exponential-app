// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>

namespace Exp {

class ApiClient;
class AuthManager;
class SiteManager;
struct AppConfig;

/**
 * Capability discovery of docs/spec.md section 15, for the current site: /version, the feature sets switched on
 * (/api/content/v1/operations), the GraphQL Session query, and access.check when the set "access" is on. Decides which
 * modes (section 2) and which screens are shown. Refreshed on site switch, sign-in and every 30 minutes.
 */
class Capabilities : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(QVariantMap version READ version NOTIFY changed)
    Q_PROPERTY(QStringList sets READ sets NOTIFY changed)
    Q_PROPERTY(QStringList operationIds READ operationIds NOTIFY changed)
    Q_PROPERTY(bool graphql READ graphql NOTIFY changed)
    Q_PROPERTY(QVariantMap currentUser READ currentUser NOTIFY changed)
    Q_PROPERTY(QVariantMap siteaccess READ siteaccess NOTIFY changed)
    Q_PROPERTY(QVariantList translations READ translations NOTIFY changed)
    Q_PROPERTY(int rootLocationId READ rootLocationId NOTIFY changed)
    Q_PROPERTY(bool readerAvailable READ readerAvailable NOTIFY changed)
    Q_PROPERTY(bool editorAvailable READ editorAvailable NOTIFY changed)
    Q_PROPERTY(bool adminAvailable READ adminAvailable NOTIFY changed)
    Q_PROPERTY(QVariantMap access READ access NOTIFY changed)
    /** GET /editorial/capabilities (set "editorial"): DraftEditing, edit locks, upload limit, languages. */
    Q_PROPERTY(QVariantMap editorial READ editorial NOTIFY changed)

public:
    Capabilities(SiteManager *sites, AuthManager *auth, ApiClient *api, const AppConfig &config, QObject *parent = nullptr);

    bool ready() const { return m_ready; }
    bool loading() const { return m_pending > 0; }
    QVariantMap version() const { return m_version; }
    QStringList sets() const { return m_sets; }
    QStringList operationIds() const { return m_operations; }
    bool graphql() const { return m_graphql; }
    QVariantMap currentUser() const { return m_user; }
    QVariantMap siteaccess() const { return m_siteaccess; }
    QVariantList translations() const { return m_translations; }
    int rootLocationId() const;
    bool readerAvailable() const;
    bool editorAvailable() const;
    bool adminAvailable() const;
    QVariantMap access() const { return m_access; }
    QVariantMap editorial() const { return m_editorial; }
    /** 1 on, 0 off, -1 not known (the site does not offer editorial/capabilities). */
    int draftEditing() const { return m_editorial.contains(QStringLiteral("draftEditing")) ? (m_editorial.value(QStringLiteral("draftEditing")).toBool() ? 1 : 0) : -1; }
    qint64 maxUploadSize() const { return m_editorial.value(QStringLiteral("maxUploadSize")).toLongLong(); }

    Q_INVOKABLE bool hasSet(const QString &set) const { return m_sets.contains(set); }
    Q_INVOKABLE bool hasOperation(const QString &id) const { return m_operations.contains(id); }
    /** access.check answer for module/function: "yes", "limited", "no", or "" when unknown. */
    Q_INVOKABLE QString accessFor(const QString &function) const { return m_access.value(function).toString(); }
    Q_INVOKABLE void refresh();
    /** A copy-to-clipboard summary for A6, without secrets or personal data. */
    Q_INVOKABLE QString diagnosticSummary() const;

Q_SIGNALS:
    void changed();

private:
    void done();
    void reset();

    SiteManager *m_sites;
    AuthManager *m_auth;
    ApiClient *m_api;
    bool m_modeReader, m_modeEditor, m_modeAdmin;
    QString m_appVersion;
    int m_generation = 0;
    int m_pending = 0;
    bool m_ready = false;
    QVariantMap m_version;
    QStringList m_sets;
    QStringList m_operations;
    bool m_graphql = false;
    QVariantMap m_user;
    QVariantMap m_siteaccess;
    QVariantList m_translations;
    QVariantMap m_access;
    QVariantMap m_editorial;
    QTimer m_timer;
};

} // namespace Exp
