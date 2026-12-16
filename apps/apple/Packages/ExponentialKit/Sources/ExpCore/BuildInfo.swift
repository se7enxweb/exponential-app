// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The build-info file of spec S2 (`build_info.json`), written by scripts/build_info.py before every build and
/// copied into the app bundle. Nothing in it is typed by hand.
public struct BuildInfo: Codable, Equatable, Sendable {
    /// An open-source component the app links, from Package.resolved.
    public struct Component: Codable, Equatable, Sendable, Identifiable {
        public var name: String
        public var version: String?
        public var url: String?
        public var license: String?
        public var id: String { name }

        public init(name: String, version: String?, url: String?, license: String?) {
            self.name = name
            self.version = version
            self.url = url
            self.license = license
        }
    }

    public var version: String
    public var line: String
    public var branch: String?
    public var commit: String?
    /// The tag of a release build; nil for a development build.
    public var tag: String?
    /// yyyy-MM-dd: the tag's date, or the build date.
    public var released: String
    /// ISO 8601
    public var buildDate: String
    public var contributors: [String]
    public var components: [Component]

    public init(version: String, line: String, branch: String?, commit: String?, tag: String?, released: String,
                buildDate: String, contributors: [String], components: [Component] = []) {
        self.version = version
        self.line = line
        self.branch = branch
        self.commit = commit
        self.tag = tag
        self.released = released
        self.buildDate = buildDate
        self.contributors = contributors
        self.components = components
    }

    private enum CodingKeys: String, CodingKey {
        case version, line, branch, commit, tag, released, buildDate, contributors, components
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(String.self, forKey: .version)
        line = (try? c.decodeIfPresent(String.self, forKey: .line)) ?? version.split(separator: ".").prefix(2).joined(separator: ".")
        branch = try? c.decodeIfPresent(String.self, forKey: .branch)
        commit = try? c.decodeIfPresent(String.self, forKey: .commit)
        tag = try? c.decodeIfPresent(String.self, forKey: .tag)
        buildDate = (try? c.decodeIfPresent(String.self, forKey: .buildDate)) ?? ""
        released = (try? c.decodeIfPresent(String.self, forKey: .released)) ?? String(buildDate.prefix(10))
        contributors = (try? c.decodeIfPresent([String].self, forKey: .contributors)) ?? []
        components = (try? c.decodeIfPresent([Component].self, forKey: .components)) ?? []
    }

    /// What a build without the file shows (previews, package tests): honest, never invented.
    public static func development(version: String = "0.0.0", now: Date = Date()) -> BuildInfo {
        let day = ISO8601DateFormatter.string(from: now, timeZone: TimeZone(identifier: "UTC")!, formatOptions: [.withFullDate])
        return BuildInfo(version: version, line: version.split(separator: ".").prefix(2).joined(separator: "."),
                         branch: nil, commit: nil, tag: nil, released: day,
                         buildDate: ISO8601DateFormatter().string(from: now), contributors: [])
    }

    public static func load(from bundle: Bundle = .main) -> BuildInfo {
        guard let url = bundle.url(forResource: "build_info", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let info = try? JSONDecoder().decode(BuildInfo.self, from: data) else {
            let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
            return .development(version: version)
        }
        return info
    }

    public var isRelease: Bool { tag != nil }

    /// "0.1 · main · a1b2c3d" (spec S2): the parts that are known.
    public var branchVersion: String {
        [line, branch, commit].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The year of the build, for the copyright line.
    public var buildYear: Int {
        Int(buildDate.prefix(4)) ?? Int(released.prefix(4)) ?? Calendar(identifier: .gregorian).component(.year, from: Date())
    }

    /// "Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors" (spec S2, as the kernel's line).
    public static func copyrightLine(startYear: Int, buildYear: Int, holder: String) -> String {
        let years = startYear >= buildYear ? "\(buildYear)" : "\(startYear) - \(buildYear)"
        return "Copyright (C) \(years) \(holder) and contributors"
    }
}
