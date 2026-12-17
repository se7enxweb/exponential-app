// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "editsession.h"
#include "capabilities.h"
#include "draftstore.h"
#include "repository.h"
#include "core/fieldcodec.h"

#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMimeDatabase>
#include <QJsonObject>
#include <QPointer>
#include <QUuid>

namespace Exp {

Repository *EditSession::s_repository = nullptr;
DraftStore *EditSession::s_drafts = nullptr;
Capabilities *EditSession::s_capabilities = nullptr;

struct UploadRef {
    int index;
    QString path;
};

EditSession::EditSession(QObject *parent)
    : QAbstractListModel(parent)
{
    // Never lose typing: the form goes to the draft store every 5 s while it changes (spec E3).
    m_autosave.setInterval(5000);
    m_autosave.setSingleShot(true);
    connect(&m_autosave, &QTimer::timeout, this, &EditSession::autosave);
}

EditSession::~EditSession()
{
    if (m_dirty && !m_key.isEmpty())
        persist(Pending::Keep);
}

int EditSession::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_fields.size());
}

QVariant EditSession::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_fields.size())
        return {};
    const auto &f = m_fields.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case FieldNameRole: return f.name;
    case IdentifierRole: return f.identifier;
    case DescriptionRole: return f.description;
    case DatatypeRole: return f.datatype;
    case EditorRole: return f.editor;
    case RequiredRole: return f.required;
    case ValueRole: return f.value;
    case ErrorRole: return f.error;
    case OptionsRole: return f.options;
    case MultipleRole: return f.multiple;
    case CoreRole: return FieldCodec::isCore(f.datatype);
    case StoredRole: return f.stored;
    }
    return {};
}

QHash<int, QByteArray> EditSession::roleNames() const
{
    return {{IdentifierRole, "identifier"}, {FieldNameRole, "fieldName"}, {DescriptionRole, "description"},
            {DatatypeRole, "datatype"},     {EditorRole, "editor"},       {RequiredRole, "required"},
            {ValueRole, "value"},           {ErrorRole, "error"},         {OptionsRole, "options"},
            {MultipleRole, "multiple"},     {CoreRole, "core"},           {StoredRole, "stored"}};
}

QString EditSession::name() const
{
    // The first text field stands for the name until the server names the object.
    for (const auto &f : m_fields) {
        if ((f.editor == QStringLiteral("text")) && !f.value.toString().trimmed().isEmpty())
            return f.value.toString().trimmed();
    }
    return m_name;
}

bool EditSession::canDiscardOnServer() const
{
    // editorialDraftsDiscard works without DraftEditing; the GraphQL discardDraft needs it
    return m_contentId > 0 && m_version > 0 && (editorialOn() || m_draftEditing != 0);
}

bool EditSession::editorialOn() const
{
    return s_capabilities && s_capabilities->hasSet(QStringLiteral("editorial"));
}

int EditSession::invalidCount() const
{
    int n = 0;
    for (const auto &f : m_fields)
        n += f.error.isEmpty() ? 0 : 1;
    return n;
}

void EditSession::setBusy(bool b)
{
    m_busy = b;
    Q_EMIT stateChanged();
}

void EditSession::fail(const ApiError &e)
{
    m_error = e;
    // BAD_USER_INPUT naming a field: the message goes to that field (spec E3)
    if (e.kind == ApiError::BadInput && !e.field.isEmpty()) {
        for (int i = 0; i < m_fields.size(); ++i) {
            if (m_fields.at(i).identifier == e.field) {
                m_fields[i].error = e.detail.isEmpty() ? QStringLiteral("server") : e.detail;
                Q_EMIT dataChanged(index(i), index(i), {ErrorRole});
            }
        }
    }
    m_busy = false;
    Q_EMIT stateChanged();
    Q_EMIT failed(e.toVariant());
}

void EditSession::loadClass(std::function<void()> then)
{
    ContentCall c;
    c.op = ContentOp::Class;
    c.identifier = m_class;
    QPointer<EditSession> self(this);
    bool delivered = false;
    s_repository->fetch(s_repository->currentSite(), c, [self, then, delivered](const QJsonObject &cls, bool, bool final, const ApiError &error) mutable {
        if (!self || delivered)
            return;
        if (!error.isError() && !cls.isEmpty()) {
            self->applyClass(cls);
            delivered = true;
            then();
            return;
        }
        if (final && error.isError()) {
            self->m_loading = false;
            self->fail(error);
        }
    });
}

void EditSession::applyClass(const QJsonObject &cls)
{
    beginResetModel();
    m_fields.clear();
    m_className = cls.value(QStringLiteral("name")).toString();
    for (const auto &v : cls.value(QStringLiteral("fields")).toArray()) {
        const auto o = v.toObject();
        Field f;
        f.identifier = o.value(QStringLiteral("identifier")).toString();
        f.name = o.value(QStringLiteral("name")).toString(f.identifier);
        f.description = o.value(QStringLiteral("description")).toString();
        f.datatype = o.value(QStringLiteral("datatype")).toString();
        f.editor = FieldCodec::editorFor(f.datatype);
        f.required = o.value(QStringLiteral("required")).toBool();
        f.options = o.value(QStringLiteral("options")).toArray().toVariantList();
        if (f.editor == QStringLiteral("hidden"))
            continue; // ezuser, ezpassword never appear (spec 9)
        f.value = FieldCodec::decode(f.datatype, QString());
        m_fields.append(f);
    }
    endResetModel();
}

void EditSession::open(int contentId, int version, const QString &language)
{
    m_contentId = contentId;
    m_version = version;
    m_language = language;
    m_key = DraftStore::keyFor(contentId, language, 0, QString());
    m_loading = true;
    m_error = ApiError{};
    Q_EMIT stateChanged();

    QVariantMap vars{{QStringLiteral("id"), contentId}};
    if (version > 0)
        vars.insert(QStringLiteral("version"), version);
    if (!language.isEmpty())
        vars.insert(QStringLiteral("language"), language);
    QPointer<EditSession> self(this);
    s_repository->api()->graphql(s_repository->currentSite(), ApiClient::document(QStringLiteral("ContentVersion")), vars,
                                 [self](const Response &r) {
        if (!self)
            return;
        if (r.error.isError()) {
            self->m_loading = false;
            self->fail(r.error);
            return;
        }
        const auto content = r.json().value(QStringLiteral("data")).toObject().value(QStringLiteral("content")).toObject();
        if (content.isEmpty()) {
            ApiError e;
            e.kind = ApiError::NotFound;
            self->m_loading = false;
            self->fail(e);
            return;
        }
        self->m_class = content.value(QStringLiteral("classIdentifier")).toString();
        self->m_name = content.value(QStringLiteral("name")).toString();
        self->m_publishedVersion = content.value(QStringLiteral("currentVersion")).toInt();
        if (self->m_language.isEmpty())
            self->m_language = content.value(QStringLiteral("language")).toString();
        self->m_key = DraftStore::keyFor(self->m_contentId, self->m_language, 0, QString());
        const auto main = content.value(QStringLiteral("mainLocation")).toObject();
        self->m_locationId = main.value(QStringLiteral("id")).toInt();
        self->m_parent = main.value(QStringLiteral("parentId")).toInt();
        // A version given that is not the published one is a draft of the user's own.
        if (self->m_version == self->m_publishedVersion)
            self->m_version = 0;
        const auto formFields = content.value(QStringLiteral("formFields")).toArray();
        self->loadClass([self, formFields] {
            if (!self)
                return;
            for (const auto &v : formFields) {
                const auto o = v.toObject();
                const auto id = o.value(QStringLiteral("identifier")).toString();
                for (int i = 0; i < self->m_fields.size(); ++i) {
                    auto &f = self->m_fields[i];
                    if (f.identifier != id)
                        continue;
                    f.stored = o.value(QStringLiteral("value")).toString();
                    f.value = f.datatype == QStringLiteral("ezboolean") && o.value(QStringLiteral("checked")).isBool()
                        ? QVariant(o.value(QStringLiteral("checked")).toBool())
                        : FieldCodec::decode(f.datatype, f.stored);
                    if (f.editor == QStringLiteral("selection") && f.value.toList().size() > 1)
                        f.multiple = true;
                }
            }
            // A local autosave newer than the server answer wins (the user's typing is never lost).
            const auto local = s_drafts->get(self->m_key);
            if (!local.isEmpty()) {
                const auto values = local.value(QStringLiteral("values")).toMap();
                for (auto &f : self->m_fields) {
                    if (values.contains(f.identifier))
                        f.value = FieldCodec::decode(f.datatype, values.value(f.identifier).toString());
                }
                if (self->m_version == 0)
                    self->m_version = local.value(QStringLiteral("version")).toInt();
                self->m_restored = !values.isEmpty();
            }
            self->beginResetModel();
            self->endResetModel();
            self->m_loading = false;
            Q_EMIT self->stateChanged();
        });
    });
}

void EditSession::create(int parentLocationId, const QString &classIdentifier, const QString &language)
{
    m_contentId = 0;
    m_version = 0;
    m_parent = parentLocationId;
    m_class = classIdentifier;
    m_language = language;
    m_localId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    // New content carries remoteId app-{uuid}: a manual retry after a lost answer is refused, not duplicated (spec 15).
    m_remoteId = QStringLiteral("app-") + m_localId;
    m_key = DraftStore::keyFor(0, language, parentLocationId, m_localId);
    m_loading = true;
    Q_EMIT stateChanged();
    QPointer<EditSession> self(this);
    loadClass([self] {
        if (!self)
            return;
        self->m_loading = false;
        Q_EMIT self->stateChanged();
    });
}

void EditSession::restore(const QString &draftKey)
{
    const auto d = s_drafts->get(draftKey);
    if (d.isEmpty())
        return;
    const int contentId = d.value(QStringLiteral("contentId")).toInt();
    if (contentId > 0) {
        open(contentId, d.value(QStringLiteral("version")).toInt(), d.value(QStringLiteral("language")).toString());
        return;
    }
    m_contentId = 0;
    m_version = 0;
    m_key = draftKey;
    m_parent = d.value(QStringLiteral("parentLocationId")).toInt();
    m_class = d.value(QStringLiteral("classIdentifier")).toString();
    m_language = d.value(QStringLiteral("language")).toString();
    m_localId = d.value(QStringLiteral("localId")).toString();
    m_remoteId = d.value(QStringLiteral("remoteId")).toString();
    m_name = d.value(QStringLiteral("name")).toString();
    m_loading = true;
    Q_EMIT stateChanged();
    const auto values = d.value(QStringLiteral("values")).toMap();
    const auto files = d.value(QStringLiteral("files")).toMap();
    QPointer<EditSession> self(this);
    loadClass([self, values, files] {
        if (!self)
            return;
        for (auto &f : self->m_fields) {
            if (values.contains(f.identifier))
                f.value = FieldCodec::decode(f.datatype, values.value(f.identifier).toString());
            if (files.contains(f.identifier))
                f.file = files.value(f.identifier).toMap();
        }
        self->m_restored = true;
        self->m_dirty = true;
        self->beginResetModel();
        self->endResetModel();
        self->m_loading = false;
        Q_EMIT self->stateChanged();
    });
}

QVariant EditSession::value(int row) const
{
    return row >= 0 && row < m_fields.size() ? m_fields.at(row).value : QVariant();
}

void EditSession::setValue(int row, const QVariant &value)
{
    if (row < 0 || row >= m_fields.size())
        return;
    auto &f = m_fields[row];
    // QML hands over JS values; dates arrive as QDateTime, lists as QVariantList.
    f.value = value;
    const auto previousError = f.error;
    f.error = f.error.isEmpty() ? QString() : FieldCodec::validate(f.datatype, value, f.required);
    if (f.error != previousError)
        Q_EMIT dataChanged(index(row), index(row), {ErrorRole});
    m_dirty = true;
    ++m_revision;
    m_autosave.start();
    Q_EMIT stateChanged();
}

void EditSession::setFile(int row, const QVariantMap &file)
{
    if (row < 0 || row >= m_fields.size())
        return;
    m_fields[row].file = file;
    m_fields[row].error.clear();
    m_dirty = true;
    m_autosave.start();
    Q_EMIT dataChanged(index(row), index(row), {ErrorRole});
    Q_EMIT stateChanged();
}

void EditSession::autosave()
{
    if (m_dirty)
        persist(Pending::Keep);
}

void EditSession::persist(Pending pending)
{
    if (!s_drafts || m_key.isEmpty())
        return;
    QVariantMap values, files;
    for (const auto &f : std::as_const(m_fields)) {
        values.insert(f.identifier, FieldCodec::encodeValue(f.datatype, f.value));
        if (!f.file.isEmpty())
            files.insert(f.identifier, f.file);
    }
    const auto existing = s_drafts->get(m_key);
    s_drafts->save({{QStringLiteral("key"), m_key},
                    {QStringLiteral("contentId"), m_contentId},
                    {QStringLiteral("version"), m_version},
                    {QStringLiteral("language"), m_language},
                    {QStringLiteral("classIdentifier"), m_class},
                    {QStringLiteral("name"), name()},
                    {QStringLiteral("parentLocationId"), m_parent},
                    {QStringLiteral("localId"), m_localId},
                    {QStringLiteral("remoteId"), m_remoteId},
                    {QStringLiteral("values"), values},
                    {QStringLiteral("files"), files},
                    {QStringLiteral("pending"), pending == Pending::Set
                         || (pending == Pending::Keep && existing.value(QStringLiteral("pending")).toBool())}});
}

bool EditSession::validateAll()
{
    bool ok = true;
    for (int i = 0; i < m_fields.size(); ++i) {
        auto &f = m_fields[i];
        QString e;
        if (f.editor == QStringLiteral("image") || f.editor == QStringLiteral("file")) {
            if (f.required && f.file.isEmpty() && f.stored.isEmpty())
                e = QStringLiteral("required");
        } else if (FieldCodec::isCore(f.datatype)) {
            e = FieldCodec::validate(f.datatype, f.value, f.required);
        }
        if (e != f.error) {
            f.error = e;
            Q_EMIT dataChanged(index(i), index(i), {ErrorRole});
        }
        ok &= e.isEmpty();
    }
    Q_EMIT stateChanged();
    return ok;
}

QVariantList EditSession::fieldInputs(QList<UploadRef> *uploads) const
{
    QVariantList out;
    for (const auto &f : m_fields) {
        if (!FieldCodec::isCore(f.datatype))
            continue; // generic fields stay as they are on the server
        if (f.editor == QStringLiteral("image") || f.editor == QStringLiteral("file")) {
            if (f.file.isEmpty())
                continue;
            // The value of a file field is the alternative text or file name (FieldInput.value); gap G10: alt text of
            // an image uploaded into an existing field is only this value.
            const auto alt = f.file.value(QStringLiteral("decorative")).toBool() ? QString() : f.file.value(QStringLiteral("alt")).toString();
            QVariantMap input{{QStringLiteral("identifier"), f.identifier},
                              {QStringLiteral("value"), f.editor == QStringLiteral("image") ? alt : f.file.value(QStringLiteral("name")).toString()}};
            uploads->append({int(out.size()), f.file.value(QStringLiteral("path")).toString()});
            out.append(input);
            continue;
        }
        const auto encoded = FieldCodec::encodeValue(f.datatype, f.value);
        // Unchanged values are not sent again (fewer surprises with workflows and translations).
        if (m_contentId > 0 && encoded == f.stored)
            continue;
        out.append(FieldCodec::encode(f.identifier, f.datatype, f.value));
    }
    return out;
}

void EditSession::handleWriteAnswer(const QJsonObject &payload)
{
    const int contentId = payload.value(QStringLiteral("contentId")).toInt();
    const int version = payload.value(QStringLiteral("version")).toInt();
    const int nodeId = payload.value(QStringLiteral("nodeId")).toInt();
    if (contentId > 0 && m_contentId <= 0) {
        // The new object exists now: the local draft moves to its key.
        s_drafts->remove(m_key);
        m_contentId = contentId;
        m_key = DraftStore::keyFor(contentId, m_language, 0, QString());
    }
    if (version > 0)
        m_version = version;
    if (nodeId > 0)
        m_locationId = nodeId;
}

void EditSession::runSave(std::function<void(bool)> then)
{
    if (s_capabilities && m_draftEditing < 0 && s_capabilities->draftEditing() >= 0)
        m_draftEditing = s_capabilities->draftEditing(); // editorial/capabilities says it: no trial and error
    if (editorialOn()) {
        restSave(then);
        return;
    }
    QList<UploadRef> refs;
    const auto fields = fieldInputs(&refs);
    QList<ApiClient::Upload> uploads;
    for (const auto &r : std::as_const(refs))
        uploads.append({QStringLiteral("fields.%1.upload").arg(r.index), r.path, QString()});

    QString op;
    QVariantMap vars{{QStringLiteral("fields"), fields}};
    if (!m_language.isEmpty())
        vars.insert(QStringLiteral("language"), m_language);
    if (m_contentId <= 0) {
        op = QStringLiteral("CreateContent");
        vars.insert(QStringLiteral("parentId"), m_parent);
        vars.insert(QStringLiteral("classIdentifier"), m_class);
        vars.insert(QStringLiteral("remoteId"), m_remoteId);
        vars.insert(QStringLiteral("publish"), false);
    } else if (m_version > 0 && m_draftEditing != 0) {
        op = QStringLiteral("UpdateDraft");
        vars.insert(QStringLiteral("id"), m_contentId);
        vars.insert(QStringLiteral("version"), m_version);
    } else {
        op = QStringLiteral("UpdateContent");
        vars.insert(QStringLiteral("id"), m_contentId);
        vars.insert(QStringLiteral("publish"), false);
    }
    if (fields.isEmpty() && m_contentId > 0 && m_version > 0) {
        then(true); // nothing changed since the last save
        return;
    }
    QPointer<EditSession> self(this);
    s_repository->api()->graphql(s_repository->currentSite(), ApiClient::document(op), vars, [self, op, then](const Response &r) {
        if (!self)
            return;
        if (r.error.isError()) {
            // Without DraftEditing (gap G4) updateDraft is not in the schema: every save makes a new draft version.
            if (op == QStringLiteral("UpdateDraft") && (r.error.code == QStringLiteral("GRAPHQL_VALIDATION_FAILED")
                                                        || r.error.detail.contains(QStringLiteral("updateDraft")))) {
                self->m_draftEditing = 0;
                self->runSave(then);
                return;
            }
            if (r.error.kind == ApiError::Network) {
                self->persist(Pending::Set); // queued, sent when online (spec 8)
                self->m_busy = false;
                Q_EMIT self->stateChanged();
                Q_EMIT self->saved(true);
                then(false);
                return;
            }
            self->fail(r.error);
            then(false);
            return;
        }
        if (op == QStringLiteral("UpdateDraft"))
            self->m_draftEditing = 1;
        const auto data = r.json().value(QStringLiteral("data")).toObject();
        const auto payload = data.begin() != data.end() ? data.begin().value().toObject() : QJsonObject();
        self->handleWriteAnswer(payload);
        // The saved values are the stored ones now.
        for (auto &f : self->m_fields) {
            f.stored = FieldCodec::encodeValue(f.datatype, f.value);
            f.file.clear();
        }
        self->m_dirty = false;
        self->persist(Pending::Clear);
        self->m_error = ApiError{};
        Q_EMIT self->stateChanged();
        then(true);
    }, uploads);
}

void EditSession::saveFailed(const ApiError &e, std::function<void(bool)> then)
{
    if (e.kind == ApiError::Network) {
        persist(Pending::Set); // queued, sent when online (spec 8)
        m_busy = false;
        Q_EMIT stateChanged();
        Q_EMIT saved(true);
        then(false);
        return;
    }
    fail(e);
    then(false);
}

void EditSession::saveDone(std::function<void(bool)> then)
{
    for (auto &f : m_fields) {
        f.stored = FieldCodec::encodeValue(f.datatype, f.value);
        f.file.clear();
    }
    m_dirty = false;
    persist(Pending::Clear);
    m_error = ApiError{};
    Q_EMIT stateChanged();
    then(true);
}

void EditSession::restSave(std::function<void(bool)> then)
{
    QList<UploadRef> unused;
    QVariantList values;
    QList<QVariantMap> files;
    for (const auto &v : fieldInputs(&unused)) {
        const auto m = v.toMap();
        bool isFile = false;
        for (const auto &f : std::as_const(m_fields)) {
            if (f.identifier == m.value(QStringLiteral("identifier")).toString() && !f.file.isEmpty()) {
                // File fields go through the media uploads (sign, PUT, commit) with their alt text (closes G10).
                QVariantMap up = f.file;
                up.insert(QStringLiteral("attribute"), f.identifier);
                up.insert(QStringLiteral("text"), m.value(QStringLiteral("value")));
                files.append(up);
                isFile = true;
            }
        }
        if (!isFile)
            values.append(m);
    }
    QPointer<EditSession> self(this);
    auto afterValues = [self, files, then](bool ok) {
        if (!self || !ok)
            return;
        if (files.isEmpty()) {
            self->saveDone(then);
            return;
        }
        self->ensureDraft([self, files, then](bool ok) {
            if (!self || !ok)
                return;
            self->uploadFiles(files, [self, then](bool ok) {
                if (self && ok)
                    self->saveDone(then);
            });
        });
    };
    if (m_contentId <= 0) {
        // editorialContentCreate: the object as a draft (publish false), its fields in one request
        QJsonObject body{{QStringLiteral("parentNodeId"), m_parent},
                         {QStringLiteral("classIdentifier"), m_class},
                         {QStringLiteral("fields"), QJsonArray::fromVariantList(values)},
                         {QStringLiteral("remoteId"), m_remoteId},
                         {QStringLiteral("publish"), false}};
        if (!m_language.isEmpty())
            body.insert(QStringLiteral("language"), m_language);
        s_repository->api()->operation(s_repository->currentSite(), "POST", QStringLiteral("/editorial/content"), {}, body,
                                       [self, afterValues, then](const Response &r) {
            if (!self)
                return;
            if (r.error.isError()) {
                self->saveFailed(r.error, then);
                return;
            }
            self->handleWriteAnswer(r.json());
            afterValues(true);
        });
        return;
    }
    if (values.isEmpty()) {
        afterValues(true);
        return;
    }
    // Field values of existing content: no REST operation writes them into a draft yet, so GraphQL does it
    // (updateDraft with DraftEditing, else updateContent with publish false: a new draft version).
    if (m_version <= 0 && m_draftEditing == 1) {
        ensureDraft([self, values, afterValues](bool ok) {
            if (self && ok)
                self->writeValues(values, afterValues);
        });
        return;
    }
    writeValues(values, afterValues);
}

void EditSession::ensureDraft(std::function<void(bool)> then)
{
    if (m_version > 0) {
        then(true);
        return;
    }
    QJsonObject body;
    if (!m_language.isEmpty())
        body.insert(QStringLiteral("language"), m_language);
    QPointer<EditSession> self(this);
    s_repository->api()->operation(s_repository->currentSite(), "POST", QStringLiteral("/editorial/objects/%1/drafts").arg(m_contentId), {}, body,
                                   [self, then](const Response &r) {
        if (!self)
            return;
        if (r.error.isError()) {
            self->saveFailed(r.error, then);
            return;
        }
        self->m_version = r.json().value(QStringLiteral("version")).toInt();
        then(self->m_version > 0);
    });
}

void EditSession::writeValues(const QVariantList &values, std::function<void(bool)> then)
{
    const bool inPlace = m_version > 0 && m_draftEditing != 0;
    const QString op = inPlace ? QStringLiteral("UpdateDraft") : QStringLiteral("UpdateContent");
    QVariantMap vars{{QStringLiteral("id"), m_contentId}, {QStringLiteral("fields"), values}};
    if (!m_language.isEmpty())
        vars.insert(QStringLiteral("language"), m_language);
    if (inPlace)
        vars.insert(QStringLiteral("version"), m_version);
    else
        vars.insert(QStringLiteral("publish"), false);
    QPointer<EditSession> self(this);
    s_repository->api()->graphql(s_repository->currentSite(), ApiClient::document(op), vars, [self, op, values, then](const Response &r) {
        if (!self)
            return;
        if (r.error.isError()) {
            if (op == QStringLiteral("UpdateDraft") && r.error.code == QStringLiteral("GRAPHQL_VALIDATION_FAILED")) {
                self->m_draftEditing = 0; // an older site without editorial/capabilities
                self->writeValues(values, then);
                return;
            }
            self->saveFailed(r.error, then);
            return;
        }
        const auto data = r.json().value(QStringLiteral("data")).toObject();
        self->handleWriteAnswer(data.begin() != data.end() ? data.begin().value().toObject() : QJsonObject());
        then(true);
    });
}

void EditSession::uploadFiles(QList<QVariantMap> files, std::function<void(bool)> then)
{
    if (files.isEmpty()) {
        then(true);
        return;
    }
    const auto file = files.takeFirst();
    const QFileInfo info(file.value(QStringLiteral("path")).toString());
    const qint64 limit = s_capabilities ? s_capabilities->maxUploadSize() : 0;
    if (!info.isReadable() || (limit > 0 && info.size() > limit)) {
        ApiError e;
        e.kind = ApiError::BadInput;
        e.code = info.isReadable() ? QStringLiteral("too_large") : QStringLiteral("file_unreadable");
        e.field = file.value(QStringLiteral("attribute")).toString();
        e.detail = info.fileName();
        fail(e);
        then(false);
        return;
    }
    QJsonObject sign{{QStringLiteral("contentId"), m_contentId},
                     {QStringLiteral("version"), m_version},
                     {QStringLiteral("attribute"), file.value(QStringLiteral("attribute")).toString()},
                     {QStringLiteral("name"), info.fileName()},
                     {QStringLiteral("type"), QMimeDatabase().mimeTypeForFile(info).name()},
                     {QStringLiteral("size"), info.size()}};
    if (!m_language.isEmpty())
        sign.insert(QStringLiteral("language"), m_language);
    const QString text = file.value(QStringLiteral("text")).toString();
    QPointer<EditSession> self(this);
    auto *api = s_repository->api();
    const auto site = s_repository->currentSite();
    api->operation(site, "POST", QStringLiteral("/media/uploads"), {}, sign, [self, api, site, info, text, files, then](const Response &r) {
        if (!self)
            return;
        if (r.error.isError()) {
            self->saveFailed(r.error, then);
            return;
        }
        const auto signed_ = r.json();
        const auto uploadId = signed_.value(QStringLiteral("upload")).toObject().value(QStringLiteral("uploadId")).toString();
        QHash<QByteArray, QByteArray> headers;
        const auto h = signed_.value(QStringLiteral("headers")).toObject();
        for (auto it = h.begin(); it != h.end(); ++it)
            headers.insert(it.key().toLatin1(), it.value().toString().toLatin1());
        api->putFile(QUrl(signed_.value(QStringLiteral("url")).toString()), headers, info.absoluteFilePath(),
                     [self, api, site, uploadId, text, files, then](const Response &put) {
            if (!self)
                return;
            if (put.error.isError()) {
                self->saveFailed(put.error, then);
                return;
            }
            api->operation(site, "POST", QStringLiteral("/media/uploads/%1/commit").arg(uploadId), {},
                           QJsonObject{{QStringLiteral("text"), text}}, [self, files, then](const Response &c) {
                if (!self)
                    return;
                if (c.error.isError()) {
                    self->saveFailed(c.error, then);
                    return;
                }
                self->uploadFiles(files, then);
            });
        });
    });
}

void EditSession::restPublish(bool ignoreConflict)
{
    QPointer<EditSession> self(this);
    auto *api = s_repository->api();
    const auto site = s_repository->currentSite();
    auto doPublish = [self, api, site] {
        api->operation(site, "POST", QStringLiteral("/editorial/objects/%1/versions/%2/publish").arg(self->m_contentId).arg(self->m_version),
                       {}, {}, [self](const Response &r) {
            if (!self)
                return;
            if (r.error.isError()) {
                if (r.error.kind == ApiError::Conflict) {
                    self->setBusy(false);
                    Q_EMIT self->conflict();
                    return;
                }
                self->fail(r.error);
                return;
            }
            const auto status = r.json().value(QStringLiteral("status")).toString().toUpper(); // draft|published|pending|cancelled
            if (status == QStringLiteral("PUBLISHED") || status == QStringLiteral("PENDING"))
                s_drafts->remove(self->m_key);
            self->m_publishedVersion = self->m_version;
            self->m_version = 0;
            self->m_dirty = false;
            self->setBusy(false);
            Q_EMIT self->published(status, self->m_locationId);
        });
    };
    if (ignoreConflict || m_publishedVersion <= 0) {
        doPublish();
        return;
    }
    // The publish operation takes no expectedVersion: the app compares the published version first (CONFLICT dialog).
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("status"), QStringLiteral("published"));
    q.addQueryItem(QStringLiteral("limit"), QStringLiteral("1"));
    api->operation(site, "GET", QStringLiteral("/editorial/objects/%1/versions").arg(m_contentId), q, {}, [self, doPublish](const Response &r) {
        if (!self)
            return;
        const auto items = r.json().value(QStringLiteral("items")).toArray();
        const int published = items.isEmpty() ? 0 : items.first().toObject().value(QStringLiteral("version")).toInt();
        if (!r.error.isError() && published > 0 && published != self->m_publishedVersion) {
            self->setBusy(false);
            Q_EMIT self->conflict();
            return;
        }
        doPublish();
    });
}

void EditSession::saveDraft()
{
    if (m_busy || !validateAll())
        return;
    setBusy(true);
    QPointer<EditSession> self(this);
    runSave([self](bool ok) {
        if (!self || !ok)
            return;
        self->setBusy(false);
        Q_EMIT self->saved(false);
    });
}

void EditSession::publish(bool ignoreConflict)
{
    if (m_busy || !validateAll())
        return;
    setBusy(true);
    QPointer<EditSession> self(this);
    auto doPublish = [self, ignoreConflict] {
        if (!self)
            return;
        if (self->editorialOn()) {
            self->restPublish(ignoreConflict);
            return;
        }
        QVariantMap vars{{QStringLiteral("id"), self->m_contentId}, {QStringLiteral("version"), self->m_version}};
        if (!ignoreConflict && self->m_publishedVersion > 0)
            vars.insert(QStringLiteral("expectedVersion"), self->m_publishedVersion);
        s_repository->api()->graphql(s_repository->currentSite(), ApiClient::document(QStringLiteral("PublishDraft")), vars,
                                     [self](const Response &r) {
            if (!self)
                return;
            if (r.error.isError()) {
                if (r.error.kind == ApiError::Conflict) {
                    self->setBusy(false);
                    Q_EMIT self->conflict();
                    return;
                }
                self->fail(r.error);
                return;
            }
            const auto payload = r.json().value(QStringLiteral("data")).toObject().value(QStringLiteral("publishDraft")).toObject();
            self->handleWriteAnswer(payload);
            const auto status = payload.value(QStringLiteral("status")).toString();
            if (status == QStringLiteral("PUBLISHED") || status == QStringLiteral("PENDING"))
                s_drafts->remove(self->m_key);
            self->m_publishedVersion = self->m_version;
            self->m_version = 0;
            self->m_dirty = false;
            self->setBusy(false);
            Q_EMIT self->published(status, self->m_locationId);
        });
    };
    if (m_dirty || m_version <= 0 || m_contentId <= 0) {
        runSave([self, doPublish](bool ok) {
            if (!self)
                return;
            if (!ok) {
                // Publish is never queued offline (spec 8): the draft is saved locally, the user confirms online.
                self->setBusy(false);
                return;
            }
            doPublish();
        });
    } else {
        doPublish();
    }
}

void EditSession::discard()
{
    QPointer<EditSession> self(this);
    auto local = [self] {
        if (!self)
            return;
        s_drafts->remove(self->m_key);
        self->m_dirty = false;
        self->m_autosave.stop();
        self->setBusy(false);
        Q_EMIT self->discarded();
    };
    if (canDiscardOnServer() && editorialOn()) {
        setBusy(true);
        s_repository->api()->operation(s_repository->currentSite(), "POST",
                                       QStringLiteral("/editorial/objects/%1/versions/%2/discard").arg(m_contentId).arg(m_version), {}, {},
                                       [self, local](const Response &r) {
            if (!self)
                return;
            if (r.error.isError() && r.error.kind != ApiError::NotFound) {
                self->fail(r.error);
                return;
            }
            local();
        });
        return;
    }
    if (canDiscardOnServer()) {
        setBusy(true);
        s_repository->api()->graphql(s_repository->currentSite(), ApiClient::document(QStringLiteral("DiscardDraft")),
                                     {{QStringLiteral("id"), m_contentId}, {QStringLiteral("version"), m_version}},
                                     [self, local](const Response &r) {
            if (!self)
                return;
            if (r.error.isError() && r.error.kind != ApiError::NotFound) {
                self->fail(r.error);
                return;
            }
            local();
        });
        return;
    }
    local();
}

QVariantMap EditSession::previewItem() const
{
    QVariantMap fields;
    // What a reader would see of the values typed so far; editors without a readable form (files, relations by id,
    // selections by id, generic values) are left out of the preview.
    for (const auto &f : m_fields) {
        if (f.editor == QStringLiteral("richtext"))
            fields.insert(f.identifier, QVariantMap{{QStringLiteral("html"), f.value.toString()}});
        else if (f.editor == QStringLiteral("text") || f.editor == QStringLiteral("textarea") || f.editor == QStringLiteral("email")
                 || f.editor == QStringLiteral("keywords") || f.editor == QStringLiteral("integer") || f.editor == QStringLiteral("float"))
            fields.insert(f.identifier, f.value);
        else if (f.editor == QStringLiteral("url") && !f.value.toMap().value(QStringLiteral("url")).toString().isEmpty())
            fields.insert(f.identifier, QVariantMap{{QStringLiteral("url"), f.value.toMap().value(QStringLiteral("url"))},
                                                    {QStringLiteral("text"), f.value.toMap().value(QStringLiteral("label"))}});
        else if (f.editor == QStringLiteral("selection")) {
            QStringList names;
            for (const auto &id : f.value.toList()) {
                for (const auto &o : f.options) {
                    if (o.toMap().value(QStringLiteral("id")).toLongLong() == id.toLongLong())
                        names.append(o.toMap().value(QStringLiteral("name")).toString());
                }
            }
            if (!names.isEmpty())
                fields.insert(f.identifier, names.join(QStringLiteral(", ")));
        }
    }
    return {{QStringLiteral("name"), name()}, {QStringLiteral("className"), m_className},
            {QStringLiteral("classIdentifier"), m_class}, {QStringLiteral("fields"), fields}};
}

} // namespace Exp
