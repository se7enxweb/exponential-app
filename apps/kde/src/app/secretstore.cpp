// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "secretstore.h"

#include <QTimer>
#include <qt6keychain/keychain.h>

namespace Exp {

SecretStore::SecretStore(const QString &service, QObject *parent)
    : QObject(parent)
    , m_service(service)
{
}

void SecretStore::read(const QString &key, ReadCallback done)
{
    auto *job = new QKeychain::ReadPasswordJob(m_service, this);
    job->setKey(key);
    job->setAutoDelete(true);
    connect(job, &QKeychain::Job::finished, this, [job, done](QKeychain::Job *) {
        const bool ok = job->error() == QKeychain::NoError;
        if (!ok && job->error() != QKeychain::EntryNotFound)
            qWarning("secret store: read failed (%d)", int(job->error())); // the message may name the key only
        if (done)
            done(ok, ok ? job->binaryData() : QByteArray());
    });
    job->start();
}

void SecretStore::write(const QString &key, const QByteArray &secret, DoneCallback done)
{
    auto *job = new QKeychain::WritePasswordJob(m_service, this);
    job->setKey(key);
    job->setBinaryData(secret);
    job->setAutoDelete(true);
    connect(job, &QKeychain::Job::finished, this, [job, done](QKeychain::Job *) {
        const bool ok = job->error() == QKeychain::NoError;
        if (!ok)
            qWarning("secret store: write failed (%d)", int(job->error()));
        if (done)
            done(ok);
    });
    job->start();
}

void SecretStore::remove(const QString &key, DoneCallback done)
{
    auto *job = new QKeychain::DeletePasswordJob(m_service, this);
    job->setKey(key);
    job->setAutoDelete(true);
    connect(job, &QKeychain::Job::finished, this, [job, done](QKeychain::Job *) {
        if (done)
            done(job->error() == QKeychain::NoError || job->error() == QKeychain::EntryNotFound);
    });
    job->start();
}

void MemorySecretStore::read(const QString &key, ReadCallback done)
{
    const bool ok = values.contains(key);
    const auto v = values.value(key);
    QTimer::singleShot(0, this, [done, ok, v] {
        if (done)
            done(ok, v);
    });
}

void MemorySecretStore::write(const QString &key, const QByteArray &secret, DoneCallback done)
{
    values.insert(key, secret);
    QTimer::singleShot(0, this, [done] {
        if (done)
            done(true);
    });
}

void MemorySecretStore::remove(const QString &key, DoneCallback done)
{
    values.remove(key);
    QTimer::singleShot(0, this, [done] {
        if (done)
            done(true);
    });
}

} // namespace Exp
