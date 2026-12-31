// ServersView.swift — list, add, edit, delete and test servers.
//
// The active server is the one the VPN connects to. "Auto-select
// fastest" tests every server and activates the quickest one that
// works. Config import (pasted link) and export (QR code) live here.
//
// Add: the + action opens ONE "Add" sheet with
// three cards — Import config, Add server, Subscription — and each
// form has a "< Back" link to the cards. The subscription section
// below renders ONLY when at least one subscription exists.

import SwiftUI

/// The one alert the screen
/// shows at a time: a delete confirmation. iOS 14
/// keeps only one.alert per view, so they share one item.
enum ServersAlert: Identifiable {
    case deleteServer(Server)
    case deleteSubscription(Subscription)

    var id: String {
        switch self {
        case .deleteServer(let s): return "server-" + s.id.uuidString
        case .deleteSubscription(let s): return "sub-" + s.id.uuidString
        }
    }
}

enum AddSheetPage {
    case cards
    case importConfig
    case manual
    case subscription
}

struct ServersView: View {
    @ObservedObject var palette = Palette.shared
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var loc: LocalizationManager
    @EnvironmentObject var router: TabRouter
    @ObservedObject var subscriptions = SubscriptionStore.shared

    @State var editingServer: Server?
    @State var showingAdd = false
    @State var addPage: AddSheetPage = .cards
    @State var importText = ""
    @State var alert: ServersAlert?
    /// A validation error for the import alert (nil = not a valid link).
    @State var importErrorText: String?
    /// Shown on the Import page itself: an alert on the screen behind
    /// the open sheet would never appear.
    @State var showImportError = false
    @State var showingScanner = false
    /// A subscription link the QR scanner read; the Subscription page
    /// opens with it once the scanner sheet has closed.
    @State var scannedSubscriptionURL: String?
    @State var subURL = ""
    @State var subAdding = false
    @State var subStatusText: String?
    // Id of the subscription being edited in the Add sheet, or nil
    // when the sheet is adding a new one. Set by the pencil on a
    // subscription row; cleared when the sheet opens for adding.
    @State var editingSubscriptionId: UUID?
    @State var showSubscriptionConfirm = false
    /// Collapsible Subscription menu (1.1.0): collapsed, only the
    /// banner header shows; expanded, the auto-update switch and the
    /// subscription rows. Starts collapsed.
    @State var subscriptionExpanded = false
    @State var exportingServer: Server?
    @State var testingId: UUID?
    @State var autoSelecting = false
    @State var autoSelectMessage: String?

    init() {}

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    TutorialAccordion(sections: serversTutorialSections, asCard: true)
                    // Fastest | Auto switch | + directly under the
                    // Tutorial, above the Subscription card (Android
                    // ServersScreen order). The orange + opens the
                    // same Add sheet the old bottom FAB opened.
                    // "Fastest" picks the fastest server on every
                    // connect (and once right away when turned on);
                    // "Auto switch" is the automatic server switch.
                    // Explanations live in the tutorial. The row
                    // mirrors in Persian (RTL).
                    HStack(spacing: 10) {
                        toggleChip(selected: settings.autoSelectOnConnect,
                                   busy: autoSelecting,
                                   icon: "wand.and.stars",
                                   title: loc.tr("servers.auto_select_short")) {
                            settings.autoSelectOnConnect.toggle()
                            if settings.autoSelectOnConnect && (vpn.state == .disconnected || vpn.state == .invalid) {
                                autoSelect()
                            }
                        }
                        toggleChip(selected: settings.autoFailover,
                                   busy: false,
                                   icon: "arrow.left.arrow.right",
                                   title: loc.tr("servers.auto_failover_short")) {
                            settings.autoFailover.toggle()
                        }
                        // Orange +: 40pt wide, 32pt high, 8pt
                        // corners; 48pt touch height.
                        Button(action: openAddSheet) {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(palette.onAccent)
                                .frame(width: 40, height: 32, alignment: .center)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.accent))
                                .contentShape(Rectangle())
                                .frame(width: 40, height: 48, alignment: .center)
                        }
                        .buttonStyle(ScaleOnPressStyle())
                        .accessibility(label: Text(loc.tr("servers.add_server")))
                    }
                    subscriptionSection
                    if let message = autoSelectMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if settings.servers.isEmpty {
                        emptyCard
                    } else {
                        ForEach(settings.servers) { server in
                            serverRow(server)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            // Cloud theme: page background behind the cards.
            .background(Color("AppBackground").edgesIgnoringSafeArea(.all))
            .navigationBarTitle(loc.tr("servers.title"), displayMode: .large)
            // 1.1.1: the Unbar logo in the top bar, like Home (the
            // large title stays under it).
            .navigationBarItems(leading: UnbarLogoView().frame(height: 38))
            .sheet(isPresented: $showingAdd) {
                addSheet
                    .environmentObject(settings)
                    .environmentObject(vpn)
                    .environmentObject(loc)
            }
            .sheet(item: $editingServer) { server in
                ServerEditView(server: server)
                    .environmentObject(settings)
                    .environmentObject(vpn)
                    .environmentObject(loc)
            }
            .sheet(item: $exportingServer) { server in
                ExportView(server: server)
                    .environmentObject(settings)
                    .environmentObject(loc)
            }
        }
        .unbarDialog(isPresented: Binding(
                             get: { alert != nil },
                             set: { if !$0 { alert = nil } }),
                         title: alertTitle,
                         message: alertMessage,
                         warning: true,
                         primaryTitle: loc.tr("common.delete"),
                         primaryRole: .accent,
                         primaryAction: {
                             if let alert = alert { performDelete(alert) }
                         },
                         secondaryTitle: loc.tr("common.cancel"),
                         secondaryAction: {})
    }

    // MARK: - Tutorial 

    /// Servers Tutorial (top of the Servers screen): the 6
    /// server topics, ungrouped. Text via loc.tr.
    var serversTutorialSections: [TutorialSection] {
        [TutorialSection(topics: [
            TutorialTopic(titleKey: "tutorial.servers.add.title",
                          bodyKey: "tutorial.servers.add.body"),
            TutorialTopic(titleKey: "tutorial.servers.import.title",
                          bodyKey: "tutorial.servers.import.body"),
            TutorialTopic(titleKey: "tutorial.servers.subscription.title",
                          bodyKey: "tutorial.servers.subscription.body"),
            TutorialTopic(titleKey: "tutorial.servers.latency.title",
                          bodyKey: "tutorial.servers.latency.body"),
            TutorialTopic(titleKey: "tutorial.servers.failover.title",
                          bodyKey: "tutorial.servers.failover.body"),
            TutorialTopic(titleKey: "tutorial.servers.edit.title",
                          bodyKey: "tutorial.servers.edit.body"),
        ])]
    }

    // MARK: - Rows

    // V1 compact server card: status dot + name + badge + latency
    // pill on the top row, a divider, then the four
    // action icons spread across one row. Selected = filled blue dot
    // + blue border; unselected = hollow grey dot + grey border.
    func toggleChip(selected: Bool, busy: Bool, icon: String, title: String,
                            action: @escaping () -> Void) -> some View {
        // Fastest / Auto switch are Auto behaviours: main chips.
        UnbarChip(title, selected: selected, role: .main,
                  systemImage: selected ? "checkmark" : icon, busy: busy,
                  cornerRadius: 8, expands: true, action: action)
    }

    func serverRow(_ server: Server) -> some View {
        let active = settings.activeServerId == server.id
            || (settings.activeServerId == nil && settings.servers.first?.id == server.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: { settings.selectServer(server) }) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: active ? "circle.fill" : "circle")
                            .font(.system(size: 10))
                            .foregroundColor(active ? Palette.shared.main : Color("Muted"))
                        Text(server.name)
                            .font(.system(size: 16, weight: .bold))
                            .lineLimit(1)
                        if server.subscriptionId != nil {
                            //: solid
                            // orange (#F7853A), white text, radius 6.
                            UnbarTag(loc.tr("subscription.badge"), role: .accent,
                                     cornerRadius: 6)
                        }
                        Spacer()
                        latencyPill(server)
                    }
                }
            }
            .buttonStyle(ScaleOnPressStyle())
            // VoiceOver: the chosen server reads as selected, and the
            // card's own buttons are also offered as actions on it
            // (swipe up/down), like Android's TalkBack custom actions.
            .accessibility(addTraits: active ? [.isSelected] : [])
            .accessibilityAction(named: Text(loc.tr("servers.test"))) {
                if testingId == nil { test(server) }
            }
            .accessibilityAction(named: Text(loc.tr("servers.export_config"))) {
                exportingServer = server
            }
            .accessibilityAction(named: Text(loc.tr("common.edit"))) {
                editingServer = server
            }
            .accessibilityAction(named: Text(loc.tr("common.delete"))) {
                alert = .deleteServer(server)
            }
            Divider()
                .padding(.top, 8)
            HStack(alignment: .center, spacing: 0) {
                Button(action: { test(server) }) {
                    if testingId == server.id {
                        ActivityIndicator()
                    } else {
                        Image(systemName: "gauge")
                    }
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .disabled(testingId != nil)
                .frame(maxWidth: .infinity)
                // (Android contentDescription) Screen-reader names for
                // the icon-only buttons: Test, Export config, Edit, Delete.
                .accessibility(label: Text(loc.tr("servers.test")))
                Button(action: { exportingServer = server }) {
                    Image(systemName: "qrcode")
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .frame(maxWidth: .infinity)
                .accessibility(label: Text(loc.tr("servers.export_config")))
                Button(action: { editingServer = server }) {
                    Image(systemName: "pencil")
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .frame(maxWidth: .infinity)
                .accessibility(label: Text(loc.tr("common.edit")))
                Button(action: { alert = .deleteServer(server) }) {
                    Image(systemName: "trash")
                        .foregroundColor(Palette.shared.accent)
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .frame(maxWidth: .infinity)
                .accessibility(label: Text(loc.tr("common.delete")))
            }
            .foregroundColor(palette.accent)
            .buttonStyle(ScaleOnPressStyle())
            .padding(.top, 6)
        }
        .padding(UnbarRadius.cardPadding)
        .background(Color("Surface"))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous)
                .stroke(active ? Palette.shared.main : Color("Outline"), lineWidth: active ? 2 : 1)
        )
    }

    /// The latency at the right of the card's top row (Android
    /// ServersScreen): a spinner while testing; a light-blue pill
    /// while a measurement exists, followed by "(dial)" when it is the
    /// connect-time dial time rather than the real generate_204 ping;
    /// orange "Unreachable" when the last test failed; nothing when
    /// never tested.
    @ViewBuilder
    func latencyPill(_ server: Server) -> some View {
        if testingId == server.id {
            ActivityIndicator()
        } else if let latency = server.lastLatencyMs {
            HStack(alignment: .center, spacing: 4) {
                UnbarTag("\u{200E}\(latency) ms", role: .main,
                         filled: false, cornerRadius: 11)
                if server.lastLatencyProbe == Server.probeDial {
                    Text(loc.tr("servers.latency_probe_dial"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        } else if server.lastTestFailed {
            Text(loc.tr("servers.unreachable"))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Palette.shared.accent)
                .lineLimit(1)
        }
    }

    /// (Android servers_empty card) Shown instead of the server list
    /// while no server exists: bold title and the no-preset note.
    var emptyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(loc.tr("servers.empty_title"))
                .font(.system(size: 17, weight: .bold))
            Text(loc.tr("servers.empty_body"))
                .font(.subheadline)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(Color("Surface"))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
        .hcOutline(cornerRadius: UnbarRadius.outer)
    }

    // MARK: - Alerts

    /// Delete confirmations: the server
    /// dialog names the server and says what happens to the active
    /// server; the subscription dialog names the link and the number
    /// of servers that go with it, and says so when the active server
    /// belongs to it. Same text as Android.
    var alertTitle: String {
        switch alert {
        case .deleteServer:
            return loc.tr("servers.delete_title")
        case .deleteSubscription:
            return loc.tr("subscription.delete_title")
        case nil:
            return ""
        }
    }

    var alertMessage: String {
        switch alert {
        case .deleteServer(let server):
            var lines = [loc.tr("servers.delete_message", server.name)]
            if isActive(server) {
                if let next = settings.servers.first(where: { $0.id != server.id }) {
                    lines.append(loc.tr("servers.delete_active_switch", next.name))
                } else {
                    lines.append(loc.tr("servers.delete_active_last"))
                }
            }
            return lines.joined(separator: "\n\n")
        case .deleteSubscription(let sub):
            var lines = [loc.tr("subscription.delete_message", sub.url, sub.serverCount)]
            let activeId = settings.activeServer?.id
            if settings.servers.contains(where: { $0.subscriptionId == sub.id && $0.id == activeId }) {
                lines.append(loc.tr("subscription.delete_active_note"))
            }
            return lines.joined(separator: "\n\n")
        case nil:
            return ""
        }
    }

    func performDelete(_ which: ServersAlert) {
        switch which {
        case .deleteServer(let server):
            deleteServer(server)
        case .deleteSubscription(let sub):
            subscriptions.deleteSubscription(id: sub.id)
        }
    }

    func isActive(_ server: Server) -> Bool {
        settings.activeServerId == server.id
            || (settings.activeServerId == nil && settings.servers.first?.id == server.id)
    }

    /// Delete one server (trash icon in the card action row): the
    /// same path as the old swipe-to-delete, via the row's index.
    func deleteServer(_ server: Server) {
        if let index = settings.servers.firstIndex(where: { $0.id == server.id }) {
            settings.deleteServer(at: IndexSet(integer: index))
        }
    }

    // MARK: - Subscription section (only when >= 1 subscription)

    var subscriptionSection: some View {
        Group {
            if !subscriptions.subscriptions.isEmpty {
                subscriptionCard
                if subscriptionExpanded {
                ForEach(subscriptions.subscriptions) { sub in
                    subscriptionRow(sub)
                        .padding(UnbarRadius.cardPadding)
                        .background(Color("Surface"))
                        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
                        .hcOutline(cornerRadius: UnbarRadius.outer)
                }
                }
            }
        }
    }

    /// The V1 subscription banner: orange-bordered card with a book
    /// icon + "Subscription" + the status on the right, the
    /// auto-update toggle row.
    var subscriptionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: { subscriptionExpanded.toggle() }) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "book")
                        .foregroundColor(Palette.shared.accent)
                    Text(loc.tr("subscription.title"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color("Ink"))
                    Spacer()
                    subscriptionStatusView
                    Image(systemName: subscriptionExpanded
                        ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color("Muted"))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ScaleOnPressStyle())
            .accessibility(label: Text(loc.tr("subscription.title")))
            if let errorMessage = subscriptionErrorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
            }
            if subscriptionExpanded {
                TCPModeSwitchRow(label: loc.tr("subscription.auto_update"),
                                 isOn: $settings.autoUpdateSubscriptions)
            }
        }
        .padding(UnbarRadius.cardPadding)
        .background(Color("Surface"))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous)
                .stroke(Palette.shared.accent, lineWidth: 1.5)
        )
    }

    /// The effective subscription status: the store's status, or the
    /// latest subscription's state when the store has none yet (same
    /// fallback as Android's effectiveSubscriptionStatus).
    var effectiveSubscriptionStatus: SubscriptionStatus {
        if let status = subscriptions.status { return status }
        if let latest = subscriptions.subscriptions
            .filter({ $0.lastUpdated != nil })
            .max(by: { ($0.lastUpdated ?? .distantPast) < ($1.lastUpdated ?? .distantPast) }) {
            return .updated(serverCount: latest.serverCount, skippedCount: 0)
        }
        return .neverUpdated
    }

    /// The error message for the current status, or nil when the
    /// status is not an error. Kept out of the view builder so the
    /// banner can use a plain `if let`.
    var subscriptionErrorMessage: String? {
        if case .error(let kind, let detail) = effectiveSubscriptionStatus {
            return subscriptionErrorText(kind: kind, detail: detail)
        }
        return nil
    }

    /// The status at the right of the banner header: Updated is an
    /// orange pill with the server count; Updating a spinner + text;
    /// NeverUpdated muted text. Error is rendered below the header.
    @ViewBuilder
    var subscriptionStatusView: some View {
        switch effectiveSubscriptionStatus {
        case .updated(let count, _):
            Text(loc.tr("subscription.status_pill", count))
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundColor(palette.onAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette.accent)
                .clipShape(Capsule())
        case .updating:
            HStack(alignment: .center, spacing: 6) {
                ActivityIndicator(color: Palette.shared.uiAccent)
                Text(loc.tr("subscription.updating"))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
            }
        case .neverUpdated:
            Text(loc.tr("subscription.never_updated"))
                .font(.footnote)
                .foregroundColor(.secondary)
        case .error:
            EmptyView()
        }
    }

    func subscriptionRow(_ sub: Subscription) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sub.url)
                .font(.subheadline)
                .lineLimit(2)
            HStack(spacing: 12) {
                Text(sub.lastUpdated.map { loc.tr("subscription.last_updated", shortDate($0)) }
                     ?? loc.tr("subscription.never_updated"))
                Text(loc.tr("subscription.server_count", sub.serverCount))
            }
            .font(.caption)
            .foregroundColor(.secondary)
            HStack(spacing: 16) {
                Button(action: { refreshSubscription(sub) }) {
                    HStack(spacing: 4) {
                        if subscriptions.updatingIds.contains(sub.id) {
                            ActivityIndicator()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(loc.tr("subscription.refresh"))
                    }
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .disabled(subscriptions.updatingIds.contains(sub.id))
                Button(action: { editSubscription(sub) }) {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                        Text(loc.tr("common.edit"))
                    }
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                Button(action: { alert = .deleteSubscription(sub) }) {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                        Text(loc.tr("common.delete"))
                    }
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .foregroundColor(Palette.shared.accent)
            }
            .font(.subheadline)
            .foregroundColor(palette.accent)
            .buttonStyle(ScaleOnPressStyle())
        }
    }

    func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: loc.effectiveCode)
        return formatter.string(from: date)
    }

    func subscriptionErrorText(kind: SubscriptionErrorKind, detail: String?) -> String {
        switch kind {
        case .emptyURL:
            return loc.tr("subscription.error_empty_url")
        case .httpScheme, .nonHttpsScheme:
            return loc.tr("subscription.error_http_scheme")
        case .invalidURL:
            return loc.tr("subscription.error_invalid_url")
        case .httpStatus:
            return loc.tr("subscription.error_http_status", detail ?? "")
        case .invalidFormat:
            return loc.tr("subscription.error_invalid_format")
        case .network:
            return loc.tr("subscription.error_network", detail ?? "")
        }
    }


}
