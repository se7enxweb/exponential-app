// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QByteArray>
#include <QHash>
#include <QObject>
#include <functional>

namespace Exp {

/**
 * Tokens and API keys live only here (docs/spec.md 6, 16): KWallet on Plasma, the Secret Service (libsecret,
 * GNOME Keyring, KeePassXC) elsewhere, through QtKeychain. Never in settings files, logs or URLs.
 */
class SecretStore : public QObject
{
    Q_OBJECT
public:
    using ReadCallback = std::function<void(bool ok, const QByteArray &secret)>;
    using DoneCallback = std::function<void(bool ok)>;

    explicit SecretStore(const QString &service, QObject *parent = nullptr);

    virtual void read(const QString &key, ReadCallback done);
    virtual void write(const QString &key, const QByteArray &secret, DoneCallback done = {});
    virtual void remove(const QString &key, DoneCallback done = {});

    static QString tokenKey(const QString &siteId) { return QStringLiteral("site/%1/session").arg(siteId); }

protected:
    QString m_service;
};

/** For tests: a secret store in memory. */
class MemorySecretStore : public SecretStore
{
    Q_OBJECT
public:
    using SecretStore::SecretStore;
    void read(const QString &key, ReadCallback done) override;
    void write(const QString &key, const QByteArray &secret, DoneCallback done = {}) override;
    void remove(const QString &key, DoneCallback done = {}) override;
    QHash<QString, QByteArray> values;
};

} // namespace Exp
