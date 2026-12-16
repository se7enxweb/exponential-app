// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// E7: the versions of an object (set `editorial`), the field difference of two, restore as a new draft, discard a
/// draft. Without the set the screen explains how to switch it on.
struct VersionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let services: SiteServices
    let content: ContentItem
    var embedded = false
    @State private var versions: [APIJSON] = []
    @State private var error: AppError?
    @State private var selected: Set<Int> = []
    @State private var diff: APIJSON?

    private var editorial: EditorialService { EditorialService(operations: services.operations) }
    private var setOn: Bool { model.currentCapabilities?.featureSets.contains("editorial") ?? false }

    var body: some View {
        wrap {
            Group {
                if !setOn {
                    FeatureSetOffView(featureSet: "editorial")
                } else {
                    List {
                        Section {
                            ForEach(Array(versions.enumerated()), id: \.offset) { _, v in
                                let number = v["version"]?.asInt ?? 0
                                let status = v["status"]?.stringValue ?? ""
                                HStack {
                                    Image(systemName: selected.contains(number) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(model.brand.accent)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                                        Text(L10n.t("versions_version_label", number)).font(.headline)
                                        HStack(spacing: Tokens.Space.xs) {
                                            Text(status)
                                            if let languages = v["languages"]?.arrayValue?.compactMap(\.stringValue), !languages.isEmpty {
                                                Text(verbatim: "· " + languages.joined(separator: ", "))
                                            }
                                            if let modified = v["modified"]?.stringValue, let date = FieldInterpreter.parseISODate(modified) {
                                                Text(verbatim: "·")
                                                Text(date, format: .dateTime.day().month().year().hour().minute())
                                            }
                                        }
                                        .font(.subheadline)
                                        .foregroundStyle(Tokens.textSecondary)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture { toggle(number) }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(selected.contains(number) ? [.isButton, .isSelected] : .isButton)
                                .contextMenu {
                                    if status == "archived" {
                                        Button { Task { await restore(number) } } label: {
                                            Label(L10n.t("versions_restore_action"), systemImage: "arrow.uturn.backward")
                                        }
                                    }
                                    if status == "draft" {
                                        Button(role: .destructive) { Task { await discard(number) } } label: {
                                            Label(L10n.t("editor_discard_action"), systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        } footer: {
                            Text(L10n.t("versions_select_hint"))
                        }
                        if let diff, let fields = diff["fields"]?.arrayValue {
                            Section(L10n.t("versions_diff_heading")) {
                                ForEach(Array(fields.enumerated()), id: \.offset) { _, f in
                                    if f["changed"]?.asBool ?? true {
                                        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                                            Text(f["identifier"]?.stringValue.map(FieldInterpreter.humanize) ?? "").font(.headline)
                                            Text(f["from"].map(FieldInterpreter.describe) ?? "")
                                                .strikethrough()
                                                .foregroundStyle(Tokens.danger)
                                                .accessibilityLabel(L10n.t("versions_before_label", f["from"].map(FieldInterpreter.describe) ?? ""))
                                            Text(f["to"].map(FieldInterpreter.describe) ?? "")
                                                .foregroundStyle(Tokens.success)
                                                .accessibilityLabel(L10n.t("versions_after_label", f["to"].map(FieldInterpreter.describe) ?? ""))
                                        }
                                        .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                    .overlay { if let error { StateView(error: error) { Task { await load() } } } }
                    .task { await load() }
                    .onChange(of: selected) { Task { await loadDiff() } }
                }
            }
            .navigationTitle(L10n.t("versions_title"))
        }
        #if os(macOS)
        .frame(minWidth: embedded ? nil : 520, minHeight: embedded ? nil : 560)
        #endif
    }

    /// In a sheet with its own stack and Close button; embedded as a tab of the object screen without them.
    @ViewBuilder
    private func wrap<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        if embedded {
            inner()
        } else {
            NavigationStack {
                inner()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_close_button")) { dismiss() } } }
            }
        }
    }

    private func toggle(_ number: Int) {
        if selected.contains(number) { selected.remove(number) } else {
            if selected.count == 2 { selected.removeAll() }
            selected.insert(number)
        }
    }

    private func load() async {
        do { versions = try await editorial.versions(objectID: content.id); error = nil } catch { self.error = AppError.from(error) }
    }

    private func loadDiff() async {
        let pair = selected.sorted()
        guard pair.count == 2 else { diff = nil; return }
        diff = try? await editorial.diff(objectID: content.id, from: pair[0], to: pair[1])
    }

    private func restore(_ version: Int) async {
        do {
            _ = try await editorial.createDraft(objectID: content.id, fromVersion: version, language: content.language)
            model.toast = L10n.t("versions_restored_toast")
            await load()
        } catch { model.toast = L10n.message(for: AppError.from(error)) }
    }

    private func discard(_ version: Int) async {
        do {
            _ = try await editorial.discard(objectID: content.id, version: version)
            await load()
        } catch { model.toast = L10n.message(for: AppError.from(error)) }
    }
}
#endif
