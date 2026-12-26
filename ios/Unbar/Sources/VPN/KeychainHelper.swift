// KeychainHelper.swift — the local SOCKS proxy password.
//
// It lives in the Keychain under the App Group access group
// (SocksKeychain, shared with the tunnel extension), so the extension
// reads it itself at start — including an on-demand start with the app
// not running — and the saved VPN provider configuration does not have
// to carry it. It is never written to UserDefaults, logs, or exported
// configs. The one exception: if the shared-Keychain write fails when
// a configuration is saved, VPNManager falls back to including the
// password in that provider configuration rather than silently
// breaking SOCKS authentication.
//
// Older builds stored it in the app's default Keychain access group;
// that item is migrated to the shared group on first read and then
// deleted, so an existing password keeps working.

import Foundation
import Security

final class KeychainHelper {
    static let shared = KeychainHelper()

    // The pre-shared-group item (app default access group).
    private let legacyService = "org.breakthebarriers.unbar.socks"
    private let legacyAccount = "socks-password"

    private init() {}

    func socksPassword() -> String {
        let shared = SocksKeychain.password()
        if !shared.isEmpty { return shared }
        let legacy = legacyPassword()
        if !legacy.isEmpty, SocksKeychain.setPassword(legacy) {
            deleteLegacyPassword()
        }
        return legacy
    }

    func setSocksPassword(_ password: String) {
        if password.isEmpty {
            deleteSocksPassword()
            return
        }
        if SocksKeychain.setPassword(password) {
            deleteLegacyPassword()
        } else {
            // Shared group unavailable: keep the password where the
            // app can still read it; VPNManager's fallback then
            // carries it in the provider configuration.
            setLegacyPassword(password)
        }
    }

    func deleteSocksPassword() {
        SocksKeychain.deletePassword()
        deleteLegacyPassword()
    }


    // MARK: - Legacy (app-only) item
    // The legacy item shares service/account with the shared item and
    // differs only by access group, so a query without a group would
    // match (and a delete would remove) both. Legacy items are
    // therefore identified by their access group — every group other
    // than the App Group — and only ever deleted by that group.
    private func legacyItems() -> [(group: String, value: String)] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: legacyAccount,
            kSecReturnData as String: true,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let group = item[kSecAttrAccessGroup as String] as? String,
                  group != AppGroup.identifier,
                  let data = item[kSecValueData as String] as? Data,
                  let value = String(data: data, encoding: .utf8) else { return nil }
            return (group: group, value: value)
        }
    }

    private func legacyPassword() -> String {
        return legacyItems().first?.value ?? ""
    }

    private func setLegacyPassword(_ password: String) {
        // Only reached when the shared-group write failed; updating
        // whichever item already exists (or adding a default-group
        // one) keeps the password readable by the app.
        guard let data = password.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: legacyAccount
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private func deleteLegacyPassword() {
        for item in legacyItems() {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: legacyService,
                kSecAttrAccount as String: legacyAccount,
                kSecAttrAccessGroup as String: item.group
            ]
            SecItemDelete(query as CFDictionary)
        }
    }
}
