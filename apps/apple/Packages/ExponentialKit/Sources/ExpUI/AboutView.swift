// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// S2 About: program, version, copyright, license, credits, support, extending, building your own, links. Every
/// value comes from the build-info file or the white-label configuration.
public struct AboutView: View {
    let config: AppConfig
    let info: BuildInfo
    let licenseText: String?
    @Environment(\.brand) private var brand
    @State private var copied = false

    public init(config: AppConfig, info: BuildInfo = .load(), licenseText: String? = AboutView.bundledLicense()) {
        self.config = config
        self.info = info
        self.licenseText = licenseText
    }

    /// The GPL text copied into the bundle from the repository's LICENSE.
    public static func bundledLicense(bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: "LICENSE", withExtension: nil) ?? bundle.url(forResource: "LICENSE", withExtension: "txt") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// The version block as copied and as VoiceOver reads it.
    public var versionSummary: String {
        [
            L10n.t("about_version_number_label") + ": " + info.version,
            L10n.t("about_branch_version_label") + ": " + info.branchVersion,
            L10n.t("about_release_version_label") + ": " + (info.tag ?? L10n.t("about_development_build")),
            L10n.t("about_release_date_label") + ": " + info.released,
        ].joined(separator: "\n")
    }

    public var body: some View {
        List {
            Section {
                HStack(spacing: Tokens.Space.lg) {
                    AppIconImage()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                        Text(config.app.name)
                            .font(.title.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(L10n.t("about_built_on"))
                            .font(.subheadline)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                }
                .padding(.vertical, Tokens.Space.sm)
                .accessibilityElement(children: .combine)
            }

            Section {
                VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                    row(L10n.t("about_version_number_label"), info.version)
                    row(L10n.t("about_branch_version_label"), info.branchVersion)
                    row(L10n.t("about_release_version_label"), info.tag ?? L10n.t("about_development_build"))
                    row(L10n.t("about_release_date_label"), info.released)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(versionSummary.replacingOccurrences(of: "\n", with: ". "))
                .accessibilityIdentifier("about.version")
                Button {
                    copyToPasteboard(versionSummary)
                    copied = true
                    AccessibilityNotification.Announcement(L10n.t("about_copied_toast")).post()
                } label: {
                    Label(copied ? L10n.t("about_copied_toast") : L10n.t("about_copy_version_action"), systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            } header: {
                heading("about_version_heading")
            }

            DocumentationSection(links: HelpLinks(config: config))

            Section {
                ForEach(HelpLinks(config: config).tryOnline) { item in
                    link(item.key, item.url, "safari")
                }
            } header: {
                heading("help_try_online_heading")
            }

            Section {
                Text(BuildInfo.copyrightLine(startYear: config.app.copyrightStartYear, buildYear: info.buildYear, holder: config.app.copyrightHolder))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("about.copyright")
            } header: {
                heading("about_copyright_heading")
            }

            Section {
                VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                    Text(L10n.t("about_license_name")).font(.headline)
                    Text(L10n.t("about_license_summary")).font(.callout).foregroundStyle(Tokens.textSecondary)
                }
                NavigationLink {
                    LicenseTextView(text: licenseText)
                } label: {
                    Label(L10n.t("about_license_read_action"), systemImage: "doc.text")
                }
                .accessibilityIdentifier("about.license")
            } header: {
                heading("about_license_heading")
            }

            Section {
                Text(L10n.t("about_credits_body"))
                if !info.contributors.isEmpty {
                    VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                        Text(L10n.t("about_contributors_label")).font(.headline)
                        Text(info.contributors.joined(separator: ", ")).foregroundStyle(Tokens.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                NavigationLink {
                    ComponentsView(components: info.components)
                } label: {
                    Label(L10n.t("about_components_link"), systemImage: "shippingbox")
                }
            } header: {
                heading("about_credits_heading")
            }

            Section {
                link("about_forum_link", config.support.forumUrl, "bubble.left.and.bubble.right")
                link("about_wiki_link", config.support.wikiUrl, "book")
                link("about_issues_link", config.support.issuesUrl, "exclamationmark.bubble")
                link("about_commercial_link", config.support.commercialUrl, "briefcase")
            } header: {
                heading("about_support_heading")
            }

            Section {
                Text(L10n.t("about_extending_body"))
                    .font(.callout)
                    .textSelection(.enabled)
            } header: {
                heading("about_extending_heading")
            }

            Section {
                Text(L10n.t("about_build_own_body"))
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                link("about_source_link", config.app.sourceUrl, "chevron.left.forwardslash.chevron.right")
            } header: {
                heading("about_build_own_heading")
            }

            Section {
                link("about_website_link", config.support.websiteUrl, "globe")
                link("about_docs_link", config.support.docsUrl, "books.vertical")
                link("settings_privacy_link", config.app.privacyUrl, "hand.raised")
            } header: {
                heading("about_links_heading")
            }
        }
        #if os(macOS)
        .listStyle(.inset)
        #else
        .listStyle(.insetGrouped)
        #endif
        .navigationTitle(L10n.t("about_title"))
        .accessibilityIdentifier("about.list")
    }

    private func heading(_ key: String) -> some View {
        Text(L10n.t(key)).accessibilityAddTraits(.isHeader)
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value).textSelection(.enabled).monospacedDigit()
        }
    }

    @ViewBuilder
    private func link(_ key: String, _ url: String?, _ symbol: String) -> some View {
        if let url, let target = URL(string: url) {
            Link(destination: target) {
                VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                    Label(L10n.t(key), systemImage: symbol)
                    Text(url).font(.caption).foregroundStyle(Tokens.textSecondary)
                }
            }
            .accessibilityHint(L10n.t("about_open_link_hint"))
            .accessibilityAddTraits(.isLink)
        }
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

/// The documentation, most prominent first: doc.exponential.earth, then the guides (About and Settings).
struct DocumentationSection: View {
    let links: HelpLinks
    var titleKey = "help_docs_heading"
    @Environment(\.brand) private var brand

    var body: some View {
        Section {
            if let url = URL(string: links.documentation.url) {
                Link(destination: url) {
                    HStack(spacing: Tokens.Space.md) {
                        Image(systemName: "book.fill")
                            .font(.title2)
                            .foregroundStyle(brand.onPrimary)
                            .frame(width: 44, height: 44)
                            .background(brand.primary, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                            Text(L10n.t("help_docs_prominent", links.documentationHost))
                                .font(.headline)
                                .foregroundStyle(Tokens.textPrimary)
                            Text(links.documentation.url).font(.caption).foregroundStyle(Tokens.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right").foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                    }
                    .padding(.vertical, Tokens.Space.xs)
                }
                .accessibilityAddTraits(.isLink)
                .accessibilityHint(L10n.t("about_open_link_hint"))
                .accessibilityIdentifier("help.docs")
            }
            ForEach(links.guides) { item in
                if let url = URL(string: item.url) {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                            Label(L10n.t(item.key), systemImage: "doc.text")
                            Text(item.url).font(.caption).foregroundStyle(Tokens.textSecondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .accessibilityAddTraits(.isLink)
                    .accessibilityHint(L10n.t("about_open_link_hint"))
                    .accessibilityIdentifier("help.\(item.key)")
                }
            }
        } header: {
            Text(L10n.t(titleKey)).accessibilityAddTraits(.isHeader)
        }
    }
}

/// The app icon of the bundle, for the About header.
struct AppIconImage: View {
    @Environment(\.brand) private var brand

    var body: some View {
        #if canImport(UIKit)
        if let icon = UIImage(named: "AboutIcon") {
            Image(uiImage: icon).resizable()
        } else {
            fallback
        }
        #elseif canImport(AppKit)
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable()
        #endif
    }

    private var fallback: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(brand.primary)
    }
}

/// The full license text, bundled (spec S2: shown in the app, never only as a link).
struct LicenseTextView: View {
    let text: String?

    var body: some View {
        ScrollView {
            Text(text ?? L10n.t("about_license_missing"))
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Tokens.Space.lg)
        }
        .navigationTitle(L10n.t("about_license_heading"))
        .accessibilityIdentifier("about.license.text")
    }
}

/// The open-source components the app links, generated from the package resolution at build time.
struct ComponentsView: View {
    let components: [BuildInfo.Component]

    var body: some View {
        List {
            Section {
                ForEach(components) { c in
                    VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                        Text(c.name + (c.version.map { " " + $0 } ?? "")).font(.headline)
                        if let license = c.license {
                            Text(license).font(.subheadline.monospaced()).foregroundStyle(Tokens.textSecondary)
                        }
                        if let url = c.url, let target = URL(string: url) {
                            Link(url, destination: target).font(.footnote)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text(L10n.t("about_components_footer"))
            }
        }
        .navigationTitle(L10n.t("about_components_link"))
    }
}
#endif
