// WidgetState.swift — (iOS, ports Android
// UnbarWidgetUpdater) the state the home-screen widget and the Live
// Activity show: the tunnel status and the connected server's display
// name (the name the user gave it, never its IP or zone).
//
// Written by the app (on every VPN status change and server choice)
// and by the tunnel extension (on start/stop, and the server it
// switched to on failover), through the App Group; each write asks
// WidgetKit to redraw. Shared by the app, the extension and the widget.

import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

enum WidgetState {
    static let kind = "UnbarWidget"
    private static let statusKey = "widgetStatus"
    private static let serverNameKey = "widgetServerName"
    private static let connectLabelKey = "widgetConnectLabel"
    private static let disconnectLabelKey = "widgetDisconnectLabel"
    private static let rtlKey = "widgetRtl"
    private static let displayStatusKey = "widgetDisplayStatus"

    /// "connected" | "connecting" | "disconnecting" | "disconnected"
    /// (Android WIDGET_STATUS_KEY values).
    static var status: String {
        return AppGroup.defaults?.string(forKey: statusKey) ?? "disconnected"
    }

    /// The display state (DisplayStatus raw value), so
    /// the widget shows the same status pill as the home card.
    /// Written by the app from StatsStore.displayStatus on every
    /// change, and by the extension at tunnel start/stop (below).
    /// "disconnected" when never written.
    static var displayStatus: String {
        return AppGroup.defaults?.string(forKey: displayStatusKey) ?? "disconnected"
    }

    static func writeDisplayStatus(_ status: String) {
        let changed = AppGroupLock.withLock { () -> Bool in
            let d = AppGroup.defaults
            guard d?.string(forKey: displayStatusKey) != status else { return false }
            d?.set(status, forKey: displayStatusKey)
            return true
        }
        if changed { reload() }
    }

    static var serverName: String {
        return AppGroup.defaults?.string(forKey: serverNameKey) ?? ""
    }

    /// The button labels in the app's own language (the widget cannot
    /// read the in-app language choice), and its direction.
    static var connectLabel: String {
        return AppGroup.defaults?.string(forKey: connectLabelKey) ?? "Connect"
    }

    static var disconnectLabel: String {
        return AppGroup.defaults?.string(forKey: disconnectLabelKey) ?? "Disconnect"
    }

    static var rtl: Bool {
        return AppGroup.defaults?.bool(forKey: rtlKey) ?? false
    }

    static func writeLabels(connect: String, disconnect: String, rtl: Bool) {
        let changed = AppGroupLock.withLock { () -> Bool in
            let d = AppGroup.defaults
            guard d?.string(forKey: connectLabelKey) != connect
                    || d?.string(forKey: disconnectLabelKey) != disconnect
                    || d?.bool(forKey: rtlKey) != rtl else { return false }
            d?.set(connect, forKey: connectLabelKey)
            d?.set(disconnect, forKey: disconnectLabelKey)
            d?.set(rtl, forKey: rtlKey)
            return true
        }
        if changed { reload() }
    }

    /// The app: status from NEVPNStatus and the server name (the
    /// connected server, else the active one, else the first).
    static func write(status: String, serverName: String) {
        let changed = AppGroupLock.withLock { () -> Bool in
            let d = AppGroup.defaults
            let changed = d?.string(forKey: statusKey) != status || d?.string(forKey: serverNameKey) != serverName
            d?.set(status, forKey: statusKey)
            d?.set(serverName, forKey: serverNameKey)
            return changed
        }
        if changed { reload() }
    }

    /// The extension: the tunnel came up (on serverName when failover
    /// switched it) or went down.
    /// Also writes the display status: a fresh core
    /// session is never authenticated yet, so a start is
    /// "authenticating" (rule 4's initial state) — never "protected"
    /// and never a stale value from the previous session. The app
    /// overwrites it with the true polled state within ~1s when it
    /// runs; while suspended, "authenticating" stands until then,
    /// which is honest for a just-started tunnel.
    static func tunnelDidChange(connected: Bool, serverName: String? = nil) {
        AppGroupLock.withLock {
            AppGroup.defaults?.set(connected ? "connected" : "disconnected", forKey: statusKey)
            AppGroup.defaults?.set(connected ? "authenticating" : "disconnected", forKey: displayStatusKey)
            if let name = serverName, !name.isEmpty {
                AppGroup.defaults?.set(name, forKey: serverNameKey)
            }
        }
        reload()
    }

    /// The extension: the core is down but the provider (and its
    /// routes) stays up — kill-switch hold or offline pause. The
    /// system VPN still reports connected, so the status stays
    /// "connected" (the button still disconnects), but the pill must
    /// never keep showing "protected": it reads "reconnecting" until
    /// a live core overwrites it.
    static func tunnelBlocked() {
        AppGroupLock.withLock {
            AppGroup.defaults?.set("connected", forKey: statusKey)
            AppGroup.defaults?.set("reconnecting", forKey: displayStatusKey)
        }
        reload()
    }

    static func reload() {
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
        #endif
    }
}
