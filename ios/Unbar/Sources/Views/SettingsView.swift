//
// SettingsView.swift — connection, resolver, proxy, bandwidth, routing and system settings.
//
// Connection settings apply when the tunnel is next started; the on-demand toggle is written to the saved VPN configuration right away. Per-app routing and a kill switch are Android-only and are deliberately NOT here: iOS per-app VPN is enterprise/MDM-only, and iOS has no true kill switch — on-demand VPN is the iOS equivalent.
//
// Resolvers: Built-in uses the bundled 2,635 resolvers (Iranian + public); Custom uses only the resolvers typed in the field; Import uses only the list imported from a.txt file (its own stored list; Custom's is never touched). Every setting auto-saves — there is no Save button on any settings section. The custom field saves on a 3s debounce (typing resets the clock) and is never rewritten while typing.

import SwiftUI
import Network
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var palette = Palette.shared
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var loc: LocalizationManager
    @EnvironmentObject var theme: ThemeManager

@State var socksPortText: String = "1080"
@State var socksPassword: String = ""
// The SOCKS "Username & password" switch.
@State var socksAuthOn = false
@State var showingLogs = false
@State var editingMainColor = false
@State var editingAccentColor = false
@State var showBackupExportConfirm = false
@State var showBackupImportPicker = false
@State var pendingBackup: UnbarBackup?
@State var showBackupRestoreConfirm = false
@State var showBackupError = false

// Check for update: whether a check is running, the release an
// available update offers (shown in the dialog), and the notice
// (up-to-date confirmation or failure) shown in an alert. iOS
// cannot install from inside the app, so the dialog opens the
// release page in Safari instead of downloading a file.
@State var updateChecking = false
@State var updateRelease: ReleaseInfo?
@State var showUpdateAlert = false
@State var updateNoticeTitle = ""
@State var updateNoticeMessage = ""
// (Android) the Custom bypass list, one entry per line, and the two
// bandwidth fields, saved as they change.
@State var bypassText = ""
@State var bandwidthUpText = "0"
@State var bandwidthDownText = "0"
// (Android mtu_live) the MTU Auto picked for the running session.
@State var autoMtuInUse = 0
// The MTU Auto measured for the next connection.
@State var measuredAutoMtu = 0

// Custom-resolver editing: the field holds its own text and only
// writes back to settings on a 3s debounce, so the field is never
// rewritten while the user is typing.
@State var customText: String = ""
@State var customSaveWorkItem: DispatchWorkItem?

// "Test resolvers" feedback: local state gives the spinner and
// the B1 stepper immediately; completion comes from the scan itself
// (VPNManager polls the core, 120s cap, works disconnected). The
// stepper shows the 3 real stages — DNS + RTT screening (live
// tested/total + responding), Soar handshake vetting (verified),
// ranking + saving (remembered count) — with an orange checkmark
// per completed stage. Blue + orange only, never green.
@State var isTestingResolvers = false
@State var scanFinished = false

// Remembered healthy resolvers (1.0.53, item 40: the single
// Soar-verified pool, capped at 96 stored entries), refreshed whenever the
// view appears or a scan finishes.
@State var remembered: [RememberedResolver] = []
//: the core's pre-scan check of the Custom / Import list
// (CoreCheckResolverList), refreshed off the main thread.
@State var listCheck: ResolverListCheck?

init() {}

var body: some View {
    NavigationView {
        Form {
            // Android SettingsScreen order: Tutorial,
            // Connection, Protection, Resolvers, Proxy, Share,
            // Bandwidth, Routing, Appearance & language, System &
            // diagnostics.
            tutorialSection
            connectionSection
            protectionSection
            resolverSection
            // Psiphon (1.1.0): after Resolvers, before Routing
            // (Android Settings order).
            PsiphonSettingsSection()
            proxySection
            // Share over hotspot / Wi-Fi.
            ShareSection()
            bandwidthSection
            routingSection
            appearanceSection
            backupSection
            supportSection
            Section(footer: Color.clear.frame(height: 56)) {
                EmptyView()
            }
        }
        .navigationBarTitle(loc.tr("settings.title"), displayMode: .large)
        // 1.1.1: the Unbar logo in the top bar, like Home (the large
        // title stays under it).
        .navigationBarItems(leading: UnbarLogoView().frame(height: 38))
        .onAppear {
            socksPortText = "\(settings.socksPort)"
            socksPassword = KeychainHelper.shared.socksPassword()
            socksAuthOn = !settings.socksUsername.isEmpty || !socksPassword.isEmpty
            customText = settings.customResolvers
            bypassText = Self.bypassLines(settings.bypassDomains)
            bandwidthUpText = "\(settings.bandwidthUpKBps)"
            bandwidthDownText = "\(settings.bandwidthDownKBps)"
            refreshAutoMtu()
            refreshRemembered()
        }
        .onDisappear {
            save()
        }
        // Measured Auto MTU refreshes on foreground return and on
        // connect/reconnect/disconnect. Event-driven only: no
        // polling, no background wakeups.
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshAutoMtu()
        }
        .onReceive(vpn.$state) { _ in
            refreshAutoMtu()
        }
        .unbarDialog(isPresented: $showUpdateAlert,
                     title: updateRelease != nil
                         ? loc.tr("update.available_title")
                         : updateNoticeTitle,
                     message: updateRelease != nil
                         ? updateDialogMessage
                         : updateNoticeMessage,
                     primaryTitle: updateRelease != nil
                         ? loc.tr("update.open_release")
                         : loc.tr("common.ok"),
                     primaryAction: {
                         if let release = updateRelease,
                            let url = URL(string: release.pageURL) {
                             UIApplication.shared.open(url, options: [:], completionHandler: nil)
                         }
                         updateRelease = nil
                     },
                     secondaryTitle: updateRelease != nil ? loc.tr("update.later") : nil,
                     secondaryAction: { updateRelease = nil })
        .sheet(isPresented: $editingMainColor) {
            ColorPickerView(role: .main)
                .environmentObject(settings)
                .environmentObject(loc)
        }
        .sheet(isPresented: $editingAccentColor) {
            ColorPickerView(role: .accent)
                .environmentObject(settings)
                .environmentObject(loc)
        }
        .unbarDialog(isPresented: $showBackupExportConfirm,
                     title: loc.tr("backup.export_title"),
                     message: loc.tr("backup.export_warning"),
                     warning: true,
                     primaryTitle: loc.tr("backup.export"),
                     primaryRole: .accent,
                     primaryAction: {
                         if let url = BackupService.writeTemporaryFile(settings: settings) {
                             ShareSheet.share(fileURL: url)
                         } else {
                             showBackupError = true
                         }
                     },
                     secondaryTitle: loc.tr("common.cancel"),
                     secondaryAction: {})
        .unbarDialog(isPresented: $showBackupRestoreConfirm,
                     title: loc.tr("backup.import_title"),
                     message: loc.tr("backup.import_message",
                                     pendingBackup?.servers.count ?? 0,
                                     pendingBackup?.subscriptions.count ?? 0),
                     warning: true,
                     primaryTitle: loc.tr("backup.import"),
                     primaryRole: .accent,
                     primaryAction: {
                         if let backup = pendingBackup {
                             BackupService.restore(backup, settings: settings)
                             customText = settings.customResolvers
                             bypassText = Self.bypassLines(settings.bypassDomains)
                         }
                         pendingBackup = nil
                     },
                     secondaryTitle: loc.tr("common.cancel"),
                     secondaryAction: { pendingBackup = nil })
        .unbarDialog(isPresented: $showBackupError,
                     title: loc.tr("common.error"),
                     message: loc.tr("backup.error"),
                     warning: true,
                     primaryTitle: loc.tr("common.ok"),
                     primaryAction: {})
        .fileImporter(isPresented: $showBackupImportPicker,
                      allowedContentTypes: [.json],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { readBackup(url) }
            case .failure:
                showBackupError = true
            }
        }
    }
}

}
