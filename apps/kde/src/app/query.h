// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QDateTime>
#include <QObject>
#include <QVariant>
#include <QVariantMap>
#include <functional>

namespace Exp {

/**
 * One answer for QML, stale-while-revalidate (docs/spec.md 8): `data` is set from the offline store at once
 * (stale = true), then replaced by the network answer. offline = the network failed and the stored answer is shown.
 */
class Query : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(QVariant data READ data NOTIFY changed)
    Q_PROPERTY(bool hasData READ hasData NOTIFY changed)
    Q_PROPERTY(QVariantMap error READ error NOTIFY changed)
    Q_PROPERTY(bool hasError READ hasError NOTIFY changed)
    Q_PROPERTY(bool stale READ stale NOTIFY changed)
    Q_PROPERTY(bool offline READ offline NOTIFY changed)
    Q_PROPERTY(QDateTime fetchedAt READ fetchedAt NOTIFY changed)
    /** Older than 5 minutes: the page shows "Updated …". */
    Q_PROPERTY(bool old READ isOld NOTIFY changed)

public:
    explicit Query(QObject *parent = nullptr);

    bool loading() const { return m_loading; }
    QVariant data() const { return m_data; }
    bool hasData() const { return m_data.isValid() && !m_data.isNull(); }
    QVariantMap error() const { return m_error; }
    bool hasError() const { return !m_error.isEmpty(); }
    bool stale() const { return m_stale; }
    bool offline() const { return m_offline; }
    QDateTime fetchedAt() const { return m_fetchedAt; }
    bool isOld() const;

    void setLoading(bool l);
    void setData(const QVariant &d, const QDateTime &fetchedAt, bool stale);
    void setError(const QVariantMap &e);
    void setOffline(bool o);

    std::function<void(Query *)> refresher;
    Q_INVOKABLE void refresh();

Q_SIGNALS:
    void changed();
    /** A write finished: ok, and the answer or the error. */
    void finished(bool ok);

private:
    bool m_loading = false;
    QVariant m_data;
    QVariantMap m_error;
    bool m_stale = false;
    bool m_offline = false;
    QDateTime m_fetchedAt;
};

} // namespace Exp
