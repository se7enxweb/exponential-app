// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// E3: the state of one edit session: the local draft (autosaved), the class contract, the server draft, and the
/// save / publish / discard logic of spec section E3 with the fall-backs of gap G4 (DraftEditing off).
@MainActor
@Observable
final class EditorModel {
    var draft: LocalDraft
    var fields: [ContentClassField] = []
    var loadError: AppError?
    var isLoading = true
    var isWorking = false
    /// BAD_USER_INPUT messages per field identifier; "" for the form.
    var fieldErrors: [String: String] = [:]
    var conflict = false
    /// Set when the site does not edit drafts in place (G4): later saves stay on the device until publish.
    var draftEditingOff = false
    var lastSaved: Date?
    var finished: WriteResult?

    private let model: AppModel
    private let services: SiteServices
    private var autosave: Task<Void, Never>?

    init(draft: LocalDraft, model: AppModel, services: SiteServices) {
        self.draft = draft
        self.model = model
        self.services = services
        // editorial.capabilities says whether the site edits drafts in place (gap G4); without it, the first
        // updateDraft that is refused finds out
        if let caps = model.currentCapabilities?.editorial { draftEditingOff = !caps.draftEditing }
    }

    var fieldOrder: [String] { fields.map(\.identifier) }

    var editableFields: [ContentClassField] {
        fields.filter { !hiddenDatatypes.contains($0.datatype) }
    }

    /// Loads the class contract, and for an existing object its stored values (the first time only).
    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let contentClass = try await services.reader.contentClass(draft.classIdentifier).value
            fields = contentClass.fields
            if draft.className.isEmpty { draft.className = contentClass.name }
            if draft.values.isEmpty {
                if let id = draft.contentID, let version = draft.serverVersion, draft.fromServerDraft,
                   let values = try? await writer.draftValues(contentID: id, version: version, language: draft.language) {
                    draft.values = values
                } else if let id = draft.contentID {
                    let stored = try await services.reader.content(id).value
                    for field in fields {
                        draft.values[field.identifier] = EditorValue.from(stored.fieldMap[field.identifier], datatype: field.datatype)
                    }
                    draft.name = stored.name
                    if !draft.isTranslation { draft.language = draft.language ?? stored.language }
                } else {
                    for field in fields { draft.values[field.identifier] = EditorValue.empty(datatype: field.datatype) }
                }
                draft.hasUnsentChanges = draft.contentID == nil
                draft.fromServerDraft = false
                persist()
            }
            startAutosave()
        } catch {
            loadError = AppError.from(error)
        }
    }

    func binding(for identifier: String) -> Binding<EditorValue> {
        Binding(get: { self.draft.values[identifier] ?? .unsupported("") }, set: { newValue in
            self.draft.values[identifier] = newValue
            self.draft.hasUnsentChanges = true
            self.draft.modified = Date()
            self.fieldErrors[identifier] = nil
        })
    }

    /// Autosave of the form to the device every 5 seconds (spec E3: never lose typing).
    private func startAutosave() {
        autosave?.cancel()
        autosave = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                self?.persist()
            }
        }
    }

    func stop() {
        autosave?.cancel()
        persist()
    }

    func persist() {
        draft.name = displayName
        model.saveDraft(draft)
    }

    /// The name of the draft as lists show it: the first text field, else the class name.
    var displayName: String {
        for field in fields {
            if case .text(let t)? = draft.values[field.identifier], !t.trimmingCharacters(in: .whitespaces).isEmpty { return t }
        }
        return draft.name.isEmpty ? draft.className : draft.name
    }

    /// Required fields without a value, checked before anything is sent.
    func missingRequired() -> [ContentClassField] {
        editableFields.filter { field in
            guard field._required else { return false }
            if case .file(nil, _)? = draft.values[field.identifier], draft.contentID != nil { return false }
            if case .unsupported? = draft.values[field.identifier] { return false }
            return draft.values[field.identifier]?.isEmpty ?? true
        }
    }

    private func validate() -> Bool {
        fieldErrors = [:]
        for field in missingRequired() { fieldErrors[field.identifier] = L10n.t("editor_required_error") }
        return fieldErrors.isEmpty
    }

    private var writer: ContentWriter { model.writer(for: services) }

    /// Save draft (spec E3): to the device always; to the site as a draft version.
    func save() async {
        persist()
        guard validate() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            if draft.contentID == nil {
                apply(try await writer.create(draft, fieldOrder: fieldOrder, publish: false))
            } else if draft.isTranslation && draft.serverVersion == nil {
                apply(try await writer.translate(draft, fieldOrder: fieldOrder, publish: false))
            } else if draft.serverVersion == nil {
                apply(try await writer.update(draft, fieldOrder: fieldOrder, publish: false))
            } else if !draftEditingOff {
                do {
                    apply(try await writer.updateDraft(draft, fieldOrder: fieldOrder))
                } catch AppError.disabled {
                    draftEditingOff = true
                    model.toast = L10n.t("editor_draftediting_off_toast")
                }
            } else {
                model.toast = L10n.t("editor_draftediting_off_toast")
            }
            lastSaved = Date()
            persist()
            if !draftEditingOff { model.toast = L10n.t("editor_saved_toast") }
        } catch {
            handle(error)
        }
    }

    /// Publish (spec E3). Never queued offline; a CONFLICT opens the merge dialog.
    func publish(force: Bool = false) async {
        persist()
        guard validate() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result: WriteResult
            if draft.contentID == nil {
                result = try await writer.create(draft, fieldOrder: fieldOrder, publish: true)
            } else if draft.isTranslation && draft.serverVersion == nil {
                result = try await writer.translate(draft, fieldOrder: fieldOrder, publish: true)
            } else if let version = draft.serverVersion, let id = draft.contentID {
                if draft.hasUnsentChanges && !draftEditingOff {
                    do {
                        apply(try await writer.updateDraft(draft, fieldOrder: fieldOrder))
                        result = try await writer.publishDraft(contentID: id, version: version, expectedVersion: force ? nil : draft.baseVersion)
                    } catch AppError.disabled {
                        draftEditingOff = true
                        result = try await writer.update(draft, fieldOrder: fieldOrder, publish: true)
                    }
                } else if draft.hasUnsentChanges {
                    result = try await writer.update(draft, fieldOrder: fieldOrder, publish: true)
                } else {
                    result = try await writer.publishDraft(contentID: id, version: version, expectedVersion: force ? nil : draft.baseVersion)
                }
            } else {
                result = try await writer.update(draft, fieldOrder: fieldOrder, publish: true)
            }
            finish(result)
        } catch AppError.conflict {
            conflict = true
        } catch {
            handle(error)
        }
    }

    /// Preview (spec E3): a preview token for the saved version, and the form shown through the reading renderers.
    var previewToken: String?

    func preview() async {
        await save()
        guard let id = draft.contentID, let version = draft.serverVersion else { return }
        previewToken = try? await writer.previewToken(contentID: id, version: version, language: draft.language)
    }

    func discard() async {
        autosave?.cancel()
        if let id = draft.contentID, let version = draft.serverVersion, !draftEditingOff {
            _ = try? await writer.discardDraft(contentID: id, version: version)
        }
        model.removeDraft(draft.id)
    }

    private func apply(_ result: WriteResult) {
        if let id = result.contentID { draft.contentID = id }
        if let version = result.version { draft.serverVersion = version }
        draft.hasUnsentChanges = false
        draft.pendingSave = false
    }

    private func finish(_ result: WriteResult) {
        switch result.status {
        case .published:
            model.toast = L10n.t("editor_published_toast")
            autosave?.cancel()
            model.removeDraft(draft.id)
            finished = result
        case .pending:
            model.toast = L10n.t("editor_pending_toast")
            autosave?.cancel()
            model.removeDraft(draft.id)
            finished = result
        case .cancelled:
            fieldErrors[""] = L10n.t("editor_cancelled_message")
        default:
            apply(result)
            persist()
        }
    }

    private func handle(_ error: Error) {
        let app = AppError.from(error)
        switch app {
        case .badInput(let field, let message):
            fieldErrors[field ?? ""] = message.isEmpty ? L10n.t("error_badinput_message") : message
        case .offline:
            draft.pendingSave = true
            persist()
            fieldErrors[""] = L10n.t("editor_offline_saved_message")
        default:
            fieldErrors[""] = L10n.message(for: app)
        }
    }

    /// Copies a picked file into the app's storage, so the draft can send it later.
    func storeUpload(data: Data, fileName: String, mimeType: String) -> EditorValue.PendingUpload? {
        let safe = fileName.replacingOccurrences(of: "/", with: "-")
        let url = model.uploadsDirectory.appendingPathComponent(UUID().uuidString + "-" + safe)
        do {
            try data.write(to: url, options: [.atomic])
            return EditorValue.PendingUpload(fileName: safe, mimeType: mimeType, localPath: url.path)
        } catch {
            return nil
        }
    }
}
#endif
