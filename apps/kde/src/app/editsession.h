// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/apierror.h"

#include <QAbstractListModel>
#include <QJsonArray>
#include <QTimer>

namespace Exp {

class Repository;
class DraftStore;

/**
 * E2/E3: the form of one object in one language, built from the class contract (GET /classes/{identifier}) and, for
 * existing content, the version read through GraphQL (ContentVersion). Saves drafts (createContent / updateContent
 * with publish:false, updateDraft when the site has DraftEditing), publishes with expectedVersion (CONFLICT -> merge
 * dialog), autosaves the form locally every 5 s, and queues a save made offline.
 */
class EditSession : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int contentId READ contentId NOTIFY stateChanged)
    Q_PROPERTY(int version READ version NOTIFY stateChanged)
    Q_PROPERTY(QString language READ language NOTIFY stateChanged)
    Q_PROPERTY(QString classIdentifier READ classIdentifier NOTIFY stateChanged)
    Q_PROPERTY(QString className READ className NOTIFY stateChanged)
    Q_PROPERTY(QString name READ name NOTIFY stateChanged)
    Q_PROPERTY(int parentLocationId READ parentLocationId NOTIFY stateChanged)
    Q_PROPERTY(int locationId READ locationId NOTIFY stateChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
    Q_PROPERTY(bool dirty READ dirty NOTIFY stateChanged)
    Q_PROPERTY(bool isNew READ isNew NOTIFY stateChanged)
    Q_PROPERTY(bool restored READ restored NOTIFY stateChanged)
    Q_PROPERTY(bool canDiscardOnServer READ canDiscardOnServer NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap error READ error NOTIFY stateChanged)
    Q_PROPERTY(int invalidCount READ invalidCount NOTIFY stateChanged)
    Q_PROPERTY(int revision MEMBER m_revision NOTIFY stateChanged)

public:
    enum Roles { IdentifierRole = Qt::UserRole + 1, FieldNameRole, DescriptionRole, DatatypeRole, EditorRole, RequiredRole,
                 ValueRole, ErrorRole, OptionsRole, MultipleRole, CoreRole, StoredRole };

    explicit EditSession(QObject *parent = nullptr);
    ~EditSession() override;
    static Repository *s_repository;
    static DraftStore *s_drafts;
    static class Capabilities *s_capabilities;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int contentId() const { return m_contentId; }
    int version() const { return m_version; }
    QString language() const { return m_language; }
    QString classIdentifier() const { return m_class; }
    QString className() const { return m_className; }
    QString name() const;
    int parentLocationId() const { return m_parent; }
    int locationId() const { return m_locationId; }
    bool loading() const { return m_loading; }
    bool busy() const { return m_busy; }
    bool dirty() const { return m_dirty; }
    bool isNew() const { return m_contentId <= 0; }
    bool restored() const { return m_restored; }
    bool canDiscardOnServer() const;
    QVariantMap error() const { return m_error.isError() ? m_error.toVariant() : QVariantMap(); }
    int invalidCount() const;

    /** Opens existing content (version 0 = a new draft of the published version). */
    Q_INVOKABLE void open(int contentId, int version, const QString &language);
    /** A new object below a location (E2), created on the first save. */
    Q_INVOKABLE void create(int parentLocationId, const QString &classIdentifier, const QString &language);
    /** Restores a draft of the draft store (E1). */
    Q_INVOKABLE void restore(const QString &draftKey);

    Q_INVOKABLE void setValue(int row, const QVariant &value);
    /** An image or file chosen on the device for a file field: {path, name, alt, decorative}. */
    Q_INVOKABLE void setFile(int row, const QVariantMap &file);
    Q_INVOKABLE QVariant value(int row) const;

    Q_INVOKABLE void saveDraft();
    Q_INVOKABLE void publish(bool ignoreConflict = false);
    Q_INVOKABLE void discard();
    Q_INVOKABLE QString draftKey() const { return m_key; }
    /** The fields as a ContentItem-like map for the preview (R3 renderers). */
    Q_INVOKABLE QVariantMap previewItem() const;

Q_SIGNALS:
    void stateChanged();
    void saved(bool queued);
    /** status: PUBLISHED, PENDING (sent for approval), CANCELLED, DRAFT */
    void published(const QString &status, int locationId);
    void conflict();
    void discarded();
    void failed(const QVariantMap &error);

private:
    struct Field {
        QString identifier, name, description, datatype, editor;
        bool required = false;
        QVariant value;
        QString stored; // the value as read from the server (string format)
        QString error;
        QVariantList options;
        bool multiple = false;
        QVariantMap file; // a local file to upload
    };

    void loadClass(std::function<void()> then);
    void applyClass(const QJsonObject &cls);
    void autosave();
    enum class Pending { Keep, Clear, Set };
    void persist(Pending pending);
    bool validateAll();
    QVariantList fieldInputs(QList<struct UploadRef> *uploads) const;
    void runSave(std::function<void(bool ok)> then);
    // The editorial feature set (REST, exponential-core 1.1): create, drafts, uploads, publish, discard.
    bool editorialOn() const;
    void restSave(std::function<void(bool ok)> then);
    void writeValues(const QVariantList &values, std::function<void(bool ok)> then);
    void ensureDraft(std::function<void(bool ok)> then);
    void uploadFiles(QList<QVariantMap> files, std::function<void(bool ok)> then);
    void saveFailed(const ApiError &e, std::function<void(bool ok)> then);
    void saveDone(std::function<void(bool ok)> then);
    void restPublish(bool ignoreConflict);
    void handleWriteAnswer(const QJsonObject &payload);
    void setBusy(bool b);
    void fail(const ApiError &e);

    QList<Field> m_fields;
    int m_contentId = 0;
    int m_version = 0;        // the draft version on the server (0 = none yet)
    int m_publishedVersion = 0; // currentVersion when the form was read (expectedVersion)
    QString m_language;
    QString m_class, m_className;
    int m_parent = 0;
    int m_locationId = 0;
    QString m_key, m_localId, m_remoteId;
    QString m_name;
    bool m_loading = false, m_busy = false, m_dirty = false, m_restored = false;
    ApiError m_error;
    QTimer m_autosave;
    int m_revision = 0;
    int m_draftEditing = -1; // unknown, 0 off, 1 on (per session; the site's graphql.ini DraftEditing, gap G4)
};

} // namespace Exp
