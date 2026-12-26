// ConnectionShare.swift — (iOS, ports Android
// ShareManager) share the connection with other devices on the phone's
// Personal Hotspot or Wi-Fi: one port serving SOCKS5 and HTTP proxy,
// out through the tunnel (core/share.go, Tunnel.StartShare).
//
// On iOS the proxy runs inside the packet tunnel extension (like
// Shadowrocket's "proxy share"), exactly while the tunnel is connected
// and the setting is on. The app writes the setting here (App Group) and
// the password to the Keychain under the App Group access group, so the
// extension reads both; the extension writes the live state back
// (running, LAN addresses, clients, error) for the Settings screen.
// Every few seconds the extension re-reads the LAN addresses and hands
// them to the core, which accepts connections only on those addresses
// (never cellular or a VPN interface) and only from private addresses.
//
// Shared by the app and the extension: nothing here is UI.

import Foundation
import Security

/// The user's sharing setting (App Group, JSON). No password here: it
/// is in the Keychain (ShareKeychain).
struct ShareConfig: Codable, Equatable {
    var enabled: Bool = false
    var port: Int = ShareCredentials.defaultPort
    var username: String = ShareCredentials.defaultUsername
    /// Default true. Off = no password at all,
    /// for a hotspot or Wi-Fi the user trusts (iOS's and Android's
    /// own Wi-Fi proxy settings have no password field).
    var requireAuth: Bool = true

    init() {}

    private static let key = "share.config"

    static func load() -> ShareConfig {
        guard let data = AppGroup.defaults?.data(forKey: key),
              let cfg = try? JSONDecoder().decode(ShareConfig.self, from: data) else {
            return ShareConfig()
        }
        return cfg
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            AppGroupLock.withLock {
                AppGroup.defaults?.set(data, forKey: ShareConfig.key)
            }
        }
    }
}

/// (Android ShareCredentials) Rules for the shared proxy's own username
/// and password. ASCII only, so every client (Telegram links, socks5://
/// URIs, HTTP Basic, TV and router proxy fields) accepts them unchanged;
/// no colon in the username (HTTP Basic splits on it); at most 64.
enum ShareCredentials {
    static let defaultUsername = "unbar"
    static let defaultPort = 8090
    static let minPassword = 8
    static let maxLen = 64

    static func validUsername(_ s: String) -> Bool {
        guard (1...maxLen).contains(s.count) else { return false }
        return s.unicodeScalars.allSatisfy {
            ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x41 && $0.value <= 0x5A)
                || ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "." || $0 == "_" || $0 == "-"
        }
    }

    /// Printable ASCII, no spaces, 8 to 64.
    static func validPassword(_ s: String) -> Bool {
        guard (minPassword...maxLen).contains(s.count) else { return false }
        return s.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7E }
    }

    /// 12 characters from an alphabet without look-alikes (no 0/o,
    /// 1/l/i), easy to type on a TV remote: ~60 bits. Made once per
    /// install, the first time sharing is turned on (Android
    /// newSharePassword).
    static func newPassword() -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
        var out = ""
        var bytes = [UInt8](repeating: 0, count: 12)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0..<12).map { _ in UInt8.random(in: 0...255) }
        }
        for b in bytes {
            out.append(alphabet[Int(b) % alphabet.count])
        }
        return out
    }
}

/// A generic-password Keychain item under the App Group access
/// group, so the app and the tunnel extension read the same item.
/// Readable after the first unlock, so an on-demand tunnel start
/// (app not running, screen locked) can still read it. This is the
/// one implementation behind ShareKeychain and SocksKeychain.
enum SharedKeychainItem {
    static func password(service: String, account: String) -> String {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }

    @discardableResult
    static func setPassword(_ value: String, service: String, account: String) -> Bool {
        if value.isEmpty { return delete(service: service, account: account) }
        guard let data = value.data(using: .utf8) else { return false }
        let query = baseQuery(service: service, account: account)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            for (k, v) in attrs { add[k] = v }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    @discardableResult
    static func delete(service: String, account: String) -> Bool {
        let status = SecItemDelete(baseQuery(service: service, account: account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private static func baseQuery(service: String, account: String) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: AppGroup.identifier
        ]
    }
}

/// The sharing password, in the Keychain under the App Group access
/// group so the extension can read it.
enum ShareKeychain {
    private static let service = "org.breakthebarriers.unbar.share"
    private static let account = "share-password"

    static func password() -> String {
        return SharedKeychainItem.password(service: service, account: account)
    }

    @discardableResult
    static func setPassword(_ value: String) -> Bool {
        return SharedKeychainItem.setPassword(value, service: service, account: account)
    }

    /// Makes the install's random password once; never replaces one
    /// that exists.
    static func ensurePassword() {
        if password().isEmpty {
            setPassword(ShareCredentials.newPassword())
        }
    }
}

/// The local SOCKS proxy password, in the Keychain under the App
/// Group access group so the extension can read it at start —
/// including an on-demand start with the app not running. That is
/// what lets the saved provider configuration omit the password
/// (TunnelConfig.socksPasswordInKeychain); the app only falls back
/// to carrying it in the configuration when this write fails.
enum SocksKeychain {
    private static let service = "org.breakthebarriers.unbar.socks"
    private static let account = "socks-password"

    static func password() -> String {
        return SharedKeychainItem.password(service: service, account: account)
    }

    @discardableResult
    static func setPassword(_ value: String) -> Bool {
        return SharedKeychainItem.setPassword(value, service: service, account: account)
    }

    @discardableResult
    static func deletePassword() -> Bool {
        return SharedKeychainItem.delete(service: service, account: account)
    }
}

/// What kind of network a LAN address is on (Android ShareManager.Kind;
/// iOS has no Bluetooth/USB distinction: tethering over USB or Bluetooth
/// also shows as the hotspot bridge).
enum ShareKind: String, Codable {
    case hotspot, wifi, usb, bluetooth, ethernet, other

    var titleKey: String {
        return "share.kind_" + rawValue
    }
}

struct ShareAddress: Codable, Equatable, Hashable {
    var ip: String
    var kind: ShareKind
    init(ip: String, kind: ShareKind) {
        self.ip = ip
        self.kind = kind
    }
}

/// The live sharing state, written by the extension (App Group, JSON).
struct ShareState: Codable, Equatable {
    var running: Bool = false
    var addresses: [ShareAddress] = []
    var clients: Int = 0
    var error: String?
    var updatedAt: TimeInterval = 0

    init() {}

    private static let key = "share.state"

    static func load() -> ShareState {
        guard let data = AppGroup.defaults?.data(forKey: key),
              let s = try? JSONDecoder().decode(ShareState.self, from: data) else {
            return ShareState()
        }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            AppGroupLock.withLock {
                AppGroup.defaults?.set(data, forKey: ShareState.key)
            }
        }
    }
}

enum ShareMessage {
    /// App -> extension: the setting changed, apply it now (the
    /// extension also re-reads it every 5 s).
    static let apply = "share.apply"
}

enum ShareLinks {
    private static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Telegram's own proxy link: one tap or scan sets Telegram up.
    static func telegram(ip: String, port: Int, requireAuth: Bool,
                                username: String, password: String) -> String {
        var s = "tg://socks?server=\(ip)&port=\(port)"
        if requireAuth {
            s += "&user=\(enc(username))&pass=\(enc(password))"
        }
        return s
    }

    /// A standard proxy URI that v2rayNG, NekoBox, Shadowrocket and
    /// similar import.
    static func socks(ip: String, port: Int, requireAuth: Bool,
                             username: String, password: String) -> String {
        var s = "socks5://"
        if requireAuth {
            s += "\(enc(username)):\(enc(password))@"
        }
        return s + "\(ip):\(port)"
    }
}

/// The phone's own private IPv4 addresses on LAN-side interfaces,
/// hotspot first (Android ShareManager.lanAddresses). iOS names:
/// bridge* = Personal Hotspot (Wi-Fi, USB and Bluetooth tethering all
/// land on the bridge), en0 = Wi-Fi, other en* = wired adapters.
/// Never cellular (pdp_ip*), VPN (utun*, ipsec*), AWDL or loopback.
enum LANAddresses {
    private static let notLAN = ["pdp_ip", "utun", "ipsec", "awdl", "llw", "lo", "ap", "anpi", "gif", "stf", "XHC"]

    static func kind(of name: String) -> ShareKind {
        if name.hasPrefix("bridge") { return .hotspot }
        if name == "en0" { return .wifi }
        if name.hasPrefix("en") { return .ethernet }
        return .other
    }

    static func isPrivate(_ a: UInt32) -> Bool {
        // a is host order.
        let b0 = (a >> 24) & 0xFF, b1 = (a >> 16) & 0xFF
        return b0 == 10 || (b0 == 172 && (16...31).contains(b1)) || (b0 == 192 && b1 == 168)
    }

    static func current() -> [ShareAddress] {
        var out: [ShareAddress] = []
        for entry in NetworkInterfaces.all() {
            guard (entry.flags & IFF_UP) != 0, (entry.flags & IFF_LOOPBACK) == 0,
                  entry.family == AF_INET else { continue }
            if notLAN.contains(where: { entry.name.hasPrefix($0) }) { continue }
            let host = UInt32(bigEndian: entry.ipv4Address)
            guard isPrivate(host) else { continue }
            let ip = "\((host >> 24) & 0xFF).\((host >> 16) & 0xFF).\((host >> 8) & 0xFF).\(host & 0xFF)"
            if !out.contains(where: { $0.ip == ip }) {
                out.append(ShareAddress(ip: ip, kind: kind(of: entry.name)))
            }
        }
        let order: [ShareKind] = [.hotspot, .wifi, .usb, .bluetooth, .ethernet, .other]
        return out.sorted { (order.firstIndex(of: $0.kind) ?? 9) < (order.firstIndex(of: $1.kind) ?? 9) }
    }

    static func csv(_ addrs: [ShareAddress]) -> String {
        return addrs.map { $0.ip }.joined(separator: ",")
    }
}
