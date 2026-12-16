// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QQuickAsyncImageProvider>

namespace Exp {

class Repository;

/**
 * image://exp/<percent-encoded URL>: images through the offline store, so a saved item shows its pictures offline and
 * every image counts against the storage limit (spec 8). Network and store work run on the GUI thread; decoding and
 * scaling run on the provider's thread.
 */
class ImageProvider : public QQuickAsyncImageProvider
{
public:
    explicit ImageProvider(Repository *repo);
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    Repository *m_repo;
};

} // namespace Exp
