// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(Security)
import Security
#endif

/// What a site is signed in with (spec section 6). Kept only in the secure store, never logged.
public enum Credential: Codable, Hashable, Sendable {
    case oauth(TokenSet)
    /// A personal API key (expk_...), the advanced option for servers without OAuth.
    case apiKey(String)

    public var bearer: String {
        switch self {
        case .oauth(let tokens): return tokens.accessToken
        case .apiKey(let key): return key
        }
    }
}

/// Secret storage: the Keychain on Apple platforms, memory in tests and on Linux.
public protocol SecretStore: Sendable {
    func read(_ account: String) throws -> Data?
    func write(_ data: Data, for account: String) throws
    func delete(_ account: String) throws
}

public extension SecretStore {
    func credential(forSite siteID: String) -> Credential? {
        guard let data = try? read(siteID) else { return nil }
        return try? JSONDecoder().decode(Credential.self, from: data)
    }

    func store(_ credential: Credential, forSite siteID: String) throws {
        try write(try JSONEncoder().encode(credential), for: siteID)
    }

    func removeCredential(forSite siteID: String) {
        try? delete(siteID)
    }
}

public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private var values: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func read(_ account: String) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return values[account]
    }

    public func write(_ data: Data, for account: String) throws {
        lock.lock(); defer { lock.unlock() }
        values[account] = data
    }

    public func delete(_ account: String) throws {
        lock.lock(); defer { lock.unlock() }
        values[account] = nil
    }
}

#if canImport(Security)
public struct KeychainError: Error, Equatable {
    public let status: OSStatus
}

/// Generic passwords in the Keychain, readable after the first unlock and never leaving the device (no iCloud
/// Keychain sync, no backup to another device).
public struct KeychainSecretStore: SecretStore {
    public let service: String

    public init(service: String) {
        self.service = service
    }

    private func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public func read(_ account: String) throws -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return result as? Data
    }

    public func write(_ data: Data, for account: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(account)
            q.merge(attributes) { $1 }
            let added = SecItemAdd(q as CFDictionary, nil)
            guard added == errSecSuccess else { throw KeychainError(status: added) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    public func delete(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
#endif
