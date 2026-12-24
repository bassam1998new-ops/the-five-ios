import Foundation
#if canImport(Security)
import Security
#endif

/// Synchronous storage makes the generation check and credential write indivisible inside the actor.
public protocol RefreshCredentialStore: Sendable {
    func read() throws -> String?
    func write(_ refreshToken: String) throws
    func clear() throws
}

/// This exact in-store marker is not a credential (valid tokens cannot contain spaces).
/// It survives a failed deletion without ever being used as an access/refresh token.
enum LocalSessionRetirement {
    static let marker = "Five session retired (not a credential)"
}

public enum RefreshCredentialStoreError: Error, Sendable, Equatable {
    case unavailable
    case invalidData
    case keychainStatus(Int32)
}

/// One device-local refresh credential, accessible while unlocked.
/// Supply an environment-specific service so staging and production cannot share credentials.
public struct KeychainRefreshCredentialStore: RefreshCredentialStore {
    private let service: String
    private let account: String

    public init(service: String, account: String = "refresh") {
        self.service = service
        self.account = account
    }

    public func read() throws -> String? {
        #if canImport(Security)
        var query = try baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound {
            return nil
        }
        try check(status)
        guard let data = value as? Data, let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw RefreshCredentialStoreError.invalidData
        }
        return token
        #else
        throw RefreshCredentialStoreError.unavailable
        #endif
    }

    public func write(_ refreshToken: String) throws {
        #if canImport(Security)
        guard !refreshToken.isEmpty else { throw RefreshCredentialStoreError.invalidData }
        let query = try baseQuery()
        let bytes = Data(refreshToken.utf8)
        let update: [String: Any] = [
            kSecValueData as String: bytes,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let existing = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if existing == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = bytes
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added = SecItemAdd(attributes as CFDictionary, nil)
            if added == errSecDuplicateItem {
                try check(SecItemUpdate(query as CFDictionary, update as CFDictionary))
            } else {
                try check(added)
            }
        } else {
            try check(existing)
        }
        #else
        throw RefreshCredentialStoreError.unavailable
        #endif
    }

    public func clear() throws {
        #if canImport(Security)
        let query = try baseQuery()
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound {
            try check(status)
        }
        #else
        throw RefreshCredentialStoreError.unavailable
        #endif
    }

    #if canImport(Security)
    private func baseQuery() throws -> [String: Any] {
        guard !service.isEmpty, !account.isEmpty else { throw RefreshCredentialStoreError.invalidData }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw RefreshCredentialStoreError.keychainStatus(status) }
    }
    #endif
}

struct DisabledRefreshCredentialStore: RefreshCredentialStore {
    func read() throws -> String? {
        nil
    }

    func write(_ refreshToken: String) throws {
        throw RefreshCredentialStoreError.unavailable
    }

    func clear() throws {}
}
