// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "query.h"

namespace Exp {

Query::Query(QObject *parent)
    : QObject(parent)
{
}

bool Query::isOld() const
{
    return m_fetchedAt.isValid() && m_fetchedAt.secsTo(QDateTime::currentDateTimeUtc()) > 300;
}

void Query::setLoading(bool l)
{
    if (m_loading == l)
        return;
    m_loading = l;
    Q_EMIT changed();
}

void Query::setData(const QVariant &d, const QDateTime &fetchedAt, bool stale)
{
    m_data = d;
    m_fetchedAt = fetchedAt;
    m_stale = stale;
    if (!stale) {
        m_offline = false;
        m_error.clear();
    }
    Q_EMIT changed();
}

void Query::setError(const QVariantMap &e)
{
    m_error = e;
    Q_EMIT changed();
}

void Query::setOffline(bool o)
{
    if (m_offline == o)
        return;
    m_offline = o;
    Q_EMIT changed();
}

void Query::refresh()
{
    if (refresher)
        refresher(this);
}

} // namespace Exp
