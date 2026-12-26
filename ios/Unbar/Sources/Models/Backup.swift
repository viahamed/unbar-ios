// Backup.swift — export / restore of settings, servers and
// subscriptions as one JSON file.
//
// A backup is a credential-bearing file: server entries carry the
// zone and public key that grant tunnel access, and subscription
// entries carry their URLs. The export UI warns about this before
// anything is shared. Passwords are never included: the SOCKS
// password and the share password live in the Keychain and are not
// part of the settings snapshot, so they cannot leak into a backup.

import Foundation

struct UnbarBackup: Codable {
    var version: Int
    var settings: AppSettingsSnapshot
    var servers: [Server]
    var subscriptions: [Subscription]
}

enum BackupService {
    static let currentVersion = 1

    static func makeBackup(settings: AppSettings) -> UnbarBackup {
        UnbarBackup(version: currentVersion,
                    settings: settings.currentSnapshot(),
                    servers: settings.servers,
                    subscriptions: SubscriptionStore.shared.subscriptions)
    }

    static func encode(_ backup: UnbarBackup) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(backup)
    }

    /// Writes the backup to a temporary file for the share sheet.
    static func writeTemporaryFile(settings: AppSettings) -> URL? {
        guard let data = encode(makeBackup(settings: settings)) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("unbar-backup.json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func decode(_ data: Data) -> UnbarBackup? {
        guard let backup = try? JSONDecoder().decode(UnbarBackup.self, from: data),
              backup.version >= 1 else { return nil }
        return backup
    }

    /// Replaces the current settings, servers and subscriptions.
    /// Only called after the user confirms the restore dialog.
    static func restore(_ backup: UnbarBackup, settings: AppSettings) {
        if let data = try? JSONEncoder().encode(backup.subscriptions) {
            AppGroup.defaults?.set(data, forKey: SharedKey.subscriptions)
            SubscriptionStore.shared.load()
        }
        settings.restoreBackup(snapshot: backup.settings, servers: backup.servers)
    }
}
