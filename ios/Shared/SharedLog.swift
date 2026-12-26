// SharedLog.swift — capped log shared by the app and the extension.
//
// Both processes append entries to the shared UserDefaults array
// (SharedKey.logLines), capped at 500 entries so it can never grow
// without bound. The user can copy this log out of the app, so it
// must never contain a secret: callers log counts and status codes,
// never subscription URLs, passwords, keys or config links — and as
// a second line of defence every message is sanitised here (control
// characters, including newlines, become spaces, so one entry can
// never forge another; URL-shaped and password-shaped tokens are
// redacted) before it is stored.
//
// Each entry has a level and a
// tag, stored in Android's export format:
// [yyyy-MM-dd HH:mm:ss.SSS] [LEVEL] [TAG] message
// With Diagnostic logs off (Settings > System & diagnostics, off by
// default) INFO and WARN entries are not recorded at all — only ERROR
// entries are kept, since they are rare and needed to see that
// something failed. Messages are capped at 1024 characters.

import Foundation

enum LogLevel: String {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
}

/// One parsed log entry for the Logs screen. Lines written before
/// ("[HH:mm:ss] message") parse as INFO with no tag.
struct LogEntry {
    var time: String
    var level: LogLevel
    var tag: String
    var message: String
}

enum SharedLog {
    static let maxLines = 500
    static let maxMessageLength = 1024

    private static let queue = DispatchQueue(label: "org.breakthebarriers.unbar.sharedlog")

    static func append(_ message: String, level: LogLevel = .info, tag: String = "Unbar") {
        // Only ERROR while diagnostics are off.
        if level != .error && !SharedFlags.diagnosticLogsOn { return }
        let text = String(sanitise(message).prefix(maxMessageLength))
        let safeTag = sanitise(tag).replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: "]", with: ")")
        let stamp = SharedLog.timestamp()
        queue.async {
            // Read-modify-write under the cross-process lock: the app
            // and the extension append concurrently.
            AppGroupLock.withLock {
                guard let defaults = AppGroup.defaults else { return }
                var lines = defaults.stringArray(forKey: SharedKey.logLines) ?? []
                lines.append("[\(stamp)] [\(level.rawValue)] [\(safeTag)] \(text)")
                if lines.count > maxLines {
                    lines.removeFirst(lines.count - maxLines)
                }
                defaults.set(lines, forKey: SharedKey.logLines)
            }
        }
    }

    /// One stored line is always one log entry, and no secret rides
    /// along: control characters (newline, carriage return, tab, …)
    /// become spaces, and URL-shaped tokens (a subscription URL or a
    /// config/proxy link can itself be a bearer secret) and
    /// password-shaped `key=value` tokens are redacted. Server names
    /// and other user text pass through with their newlines removed.
    static func sanitise(_ message: String) -> String {
        var text = String(message.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        })
        let patterns = [
            // scheme://… up to whitespace (https, unbar, tg, socks5, …)
            "[A-Za-z][A-Za-z0-9+.-]*://\\S+",
            // password/pass/secret/token/key = value or: value
            "(?i)\\b(password|passwd|pass|secret|token|api[-_]?key)\\s*[:=]\\s*\\S+",
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                text = regex.stringByReplacingMatches(
                    in: text, range: NSRange(text.startIndex..., in: text),
                    withTemplate: "<redacted>")
            }
        }
        return text
    }

    static func info(_ tag: String, _ message: String) { append(message, level: .info, tag: tag) }
    static func warn(_ tag: String, _ message: String) { append(message, level: .warn, tag: tag) }
    static func error(_ tag: String, _ message: String) { append(message, level: .error, tag: tag) }

    static func read() -> [String] {
        return AppGroup.defaults?.stringArray(forKey: SharedKey.logLines) ?? []
    }

    static func clear() {
        queue.async {
            AppGroupLock.withLock {
                AppGroup.defaults?.removeObject(forKey: SharedKey.logLines)
            }
        }
    }

    /// Splits a stored line into time (HH:mm:ss), level, tag, message.
    static func parse(_ line: String) -> LogEntry {
        // New format: "[date time] [LEVEL] [TAG] message".
        if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
            let stamp = String(line[line.index(after: line.startIndex)..<close])
            var rest = Substring(line[line.index(after: close)...]).drop(while: { $0 == " " })
            var level = LogLevel.info
            var tag = ""
            if rest.hasPrefix("["), let lc = rest.firstIndex(of: "]"),
               let parsed = LogLevel(rawValue: String(rest[rest.index(after: rest.startIndex)..<lc])) {
                level = parsed
                rest = rest[rest.index(after: lc)...].drop(while: { $0 == " " })
                if rest.hasPrefix("["), let tc = rest.firstIndex(of: "]") {
                    tag = String(rest[rest.index(after: rest.startIndex)..<tc])
                    rest = rest[rest.index(after: tc)...].drop(while: { $0 == " " })
                }
            }
            // "yyyy-MM-dd HH:mm:ss.SSS" -> "HH:mm:ss"; legacy is "HH:mm:ss".
            var time = stamp
            if let space = stamp.firstIndex(of: " ") {
                time = String(stamp[stamp.index(after: space)...].prefix(8))
            }
            return LogEntry(time: time, level: level, tag: tag, message: String(rest))
        }
        return LogEntry(time: "", level: .info, tag: "", message: line)
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }
}
