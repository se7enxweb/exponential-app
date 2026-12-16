// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "imageprovider.h"
#include "repository.h"

#include <QBuffer>
#include <QImageReader>
#include <QMutex>
#include <QQuickTextureFactory>
#include <QThreadPool>
#include <QUrl>

namespace Exp {

namespace {

class AsyncImageResponse : public QQuickImageResponse
{
public:
    explicit AsyncImageResponse(const QSize &requested)
        : m_requested(requested)
    {
    }

    QQuickTextureFactory *textureFactory() const override
    {
        QMutexLocker lock(&m_mutex);
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    QString errorString() const override
    {
        QMutexLocker lock(&m_mutex);
        return m_error;
    }

    // Called once, on the GUI thread; decoding goes to the thread pool, then finished() is emitted.
    void deliver(const QByteArray &bytes)
    {
        if (bytes.isEmpty()) {
            {
                QMutexLocker lock(&m_mutex);
                m_error = QStringLiteral("not available");
            }
            Q_EMIT finished();
            return;
        }
        QThreadPool::globalInstance()->start([this, bytes] {
            QBuffer buffer;
            buffer.setData(bytes);
            buffer.open(QIODevice::ReadOnly);
            QImageReader reader(&buffer);
            reader.setAutoTransform(true);
            const QSize original = reader.size();
            if (original.isValid() && original.width() > 0 && (m_requested.width() > 0 || m_requested.height() > 0)) {
                // A requested width or height of 0 means "keep the aspect ratio"; images are only scaled down.
                QSize bound(m_requested.width() > 0 ? m_requested.width() : INT_MAX / 2,
                            m_requested.height() > 0 ? m_requested.height() : INT_MAX / 2);
                QSize size = original.scaled(bound, Qt::KeepAspectRatio);
                if (size.width() < original.width() && size.width() > 0 && size.height() > 0)
                    reader.setScaledSize(size);
            }
            const auto image = reader.read();
            {
                QMutexLocker lock(&m_mutex);
                m_image = image;
                if (image.isNull())
                    m_error = reader.errorString();
            }
            Q_EMIT finished();
        });
    }

private:
    QSize m_requested;
    mutable QMutex m_mutex;
    QImage m_image;
    QString m_error;
};

} // namespace

ImageProvider::ImageProvider(Repository *repo)
    : m_repo(repo)
{
}

QQuickImageResponse *ImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *response = new AsyncImageResponse(requestedSize);
    const auto url = QUrl::fromPercentEncoding(id.toLatin1());
    Repository *repo = m_repo;
    // The engine keeps the response until finished() is emitted, so the raw pointer stays valid.
    QMetaObject::invokeMethod(repo, [repo, response, url] {
        repo->fetchImage(url, [response](const QByteArray &bytes) { response->deliver(bytes); });
    }, Qt::QueuedConnection);
    return response;
}

} // namespace Exp
