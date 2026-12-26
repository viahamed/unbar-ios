// ServersAddSheet.swift — the Add sheet (import config, manual
// server, subscription), its actions and the export sheet
// (split from ServersView.swift; move-only).

import SwiftUI

extension ServersView {
    // MARK: - Add sheet (Model C)

    func openAddSheet() {
        editingSubscriptionId = nil
        addPage = .cards
        showingAdd = true
    }

    var addSheet: some View {
        Group {
            if addPage == .manual {
                // ServerEditView brings its own NavigationView; its
                // leading item is "< Back" to the cards.
                ServerEditView(server: nil, onBack: { addPage = .cards })
                    .environmentObject(settings)
                    .environmentObject(vpn)
                    .environmentObject(loc)
            } else {
                NavigationView {
                    addSheetBody
                        .navigationBarTitle(loc.tr("servers.add_sheet_title"),
                                            displayMode: .inline)
                        .navigationBarItems(trailing: Button(action: { showingAdd = false }) {
                            Text(loc.tr("common.cancel"))
                                .foregroundColor(.primary)
                        })
                }
            }
        }
    }

    var addSheetBody: some View {
        Group {
            switch addPage {
            case .cards:
                cardsPage
            case .importConfig:
                importPage
            case .subscription:
                subscriptionPage
            case .manual:
                EmptyView()
            }
        }
    }

    var cardsPage: some View {
        List {
            addCard(icon: "square.and.arrow.down",
                    title: loc.tr("servers.import"),
                    subtitle: loc.tr("servers.add_card_import_subtitle")) {
                addPage = .importConfig
            }
            addCard(icon: "server.rack",
                    title: loc.tr("servers.add"),
                    subtitle: loc.tr("servers.add_card_server_subtitle")) {
                addPage = .manual
            }
            addCard(icon: "link",
                    title: loc.tr("subscription.title"),
                    subtitle: loc.tr("servers.add_card_subscription_subtitle")) {
                subStatusText = nil
                editingSubscriptionId = nil
                addPage = .subscription
            }
        }
        .listStyle(GroupedListStyle())
    }

    func addCard(icon: String, title: String, subtitle: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 24))
                    .foregroundColor(Palette.shared.accent)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(ScaleOnPressStyle())
    }

    var backButton: some View {
        Button(action: { addPage = .cards }) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                Text(loc.tr("common.back"))
            }
            .foregroundColor(.primary)
        }
        .buttonStyle(ScaleOnPressStyle())
    }

    // MARK: - Import page

    var importPage: some View {
        Form {
            Section {
                backButton
            }
            Section(header: Text(loc.tr("servers.import_title"))) {
                TextField(loc.tr("servers.import_placeholder"),
                          text: $importText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                NoteText(loc.tr("servers.import_hint"))
            }
            Section {
                Button(action: { showingScanner = true }) {
                    HStack {
                        Image(systemName: "qrcode.viewfinder")
                        Text(loc.tr("servers.scan_qr"))
                    }
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                Button(action: pasteImport) {
                    HStack {
                        Image(systemName: "doc.on.clipboard")
                        Text(loc.tr("common.paste"))
                    }
                    .foregroundColor(.primary)
                }
                .buttonStyle(ScaleOnPressStyle())
                Button(action: doImport) {
                    Text(loc.tr("servers.import_button"))
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .unbarDialog(isPresented: $showImportError,
                     title: loc.tr("servers.import_error_title"),
                     message: importErrorText ?? loc.tr("servers.import_invalid"),
                     warning: true,
                     primaryTitle: loc.tr("common.close"),
                     primaryAction: { importErrorText = nil })
        .sheet(isPresented: $showingScanner, onDismiss: {
            // Switch pages only once the scanner has gone, so the
            // sheet's host (this page) is still there while it closes.
            if let url = scannedSubscriptionURL {
                scannedSubscriptionURL = nil
                subURL = url
                subStatusText = nil
                editingSubscriptionId = nil
                addPage = .subscription
            }
        }) {
            QRScannerView(onCode: { code in
                //: a scanned
                // subscription link (an HTTPS URL, as the export
                // sheet's subscription QR carries) opens the
                // Subscription page with the link filled in; the user
                // still taps Add. Anything else re-opens the Import
                // page, pre-filled with the scanned link.
                let scanned = code.trimmingCharacters(in: .whitespacesAndNewlines)
                if scanned.lowercased().hasPrefix("https://") {
                    scannedSubscriptionURL = scanned
                } else {
                    importText = code
                    addPage = .importConfig
                }
            })
            .environmentObject(loc)
        }
    }

    func pasteImport() {
        if let text = UIPasteboard.general.string {
            importText = text
        }
    }

    /// (Android importConfigString) A valid link is never added here:
    /// it is staged for the app-wide confirmation dialog (server, zone,
    /// key fingerprint, resolver effect, not activated), which opens
    /// once this sheet has closed.
    func doImport() {
        guard let config = ConfigCodec.importConfig(from: importText) else {
            importErrorText = nil
            showImportError = true
            return
        }
        if let error = ServerValidation.validateEntry(servers: settings.servers, excludeId: nil,
                                                      zone: config.server.zone,
                                                      publicKeyB64: config.server.serverKeyB64) {
            importErrorText = error
            showImportError = true
            return
        }
        importText = ""
        showingAdd = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            settings.pendingImportResolvers = config.resolvers
            settings.pendingImport = config.server
        }
    }

    // MARK: - Subscription page

    var subscriptionPage: some View {
        Form {
            Section {
                backButton
            }
            Section(header: Text(loc.tr("subscription.title"))) {
                TextField(loc.tr("subscription.url_label"), text: $subURL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
                }
            Section {
                Button(action: pasteSubscription) {
                    HStack {
                        Image(systemName: "doc.on.clipboard")
                        Text(loc.tr("common.paste"))
                    }
                    .foregroundColor(.primary)
                }
                .buttonStyle(ScaleOnPressStyle())
                Button(action: saveSubscription) {
                    HStack {
                        Text(loc.tr(editingSubscriptionId != nil ? "common.save" : "servers.add_action"))
                        Spacer()
                        if subAdding {
                            ActivityIndicator()
                        }
                    }
                }
                .buttonStyle(ScaleOnPressStyle(tinted: true))
                .disabled(subURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || subAdding)
                if let status = subStatusText {
                    Text(status)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .unbarDialog(isPresented: $showSubscriptionConfirm,
                     title: loc.tr("subscription.add_confirm_title"),
                     message: loc.tr("subscription.add_confirm_message",
                                     subURL.trimmingCharacters(in: .whitespacesAndNewlines)),
                     primaryTitle: loc.tr("servers.add_action"),
                     primaryRole: .accent,
                     primaryAction: { addSubscription() },
                     secondaryTitle: loc.tr("common.cancel"),
                     secondaryAction: {})
    }

    func pasteSubscription() {
        if let text = UIPasteboard.general.string {
            subURL = text
        }
    }

    // In edit mode the action updates the existing subscription by id
    // (its servers stay linked); otherwise it adds a new subscription.
    func saveSubscription() {
        if let id = editingSubscriptionId {
            updateSubscription(id: id)
        } else {
            // Confirm before adding: the link is fetched and its
            // servers are added to the list.
            showSubscriptionConfirm = true
        }
    }

    func editSubscription(_ sub: Subscription) {
        subURL = sub.url
        subStatusText = nil
        editingSubscriptionId = sub.id
        addPage = .subscription
        showingAdd = true
    }

    func updateSubscription(id: UUID) {
        let url = subURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        subAdding = true
        subStatusText = nil
        subscriptions.updateSubscriptionUrl(id: id, url: url) { status in
            subAdding = false
            switch status {
            case .updated(let count, let skipped):
                if skipped > 0 {
                    subStatusText = String(format: loc.tr("subscription.status_updated_skipped"),
                                           locale: Locale(identifier: loc.effectiveCode),
                                           count, skipped)
                } else {
                    subStatusText = loc.tr("subscription.status_updated", count)
                }
                subURL = ""
                editingSubscriptionId = nil
            case .error(let kind, let detail):
                subStatusText = subscriptionErrorText(kind: kind, detail: detail)
            case .updating, .neverUpdated:
                subStatusText = nil
            }
        }
    }

    func addSubscription() {
        let url = subURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        subAdding = true
        subStatusText = nil
        subscriptions.addOrUpdateSubscription(url: url) { status in
            subAdding = false
            switch status {
            case .updated(let count, let skipped):
                if skipped > 0 {
                    subStatusText = String(format: loc.tr("subscription.status_updated_skipped"),
                                           locale: Locale(identifier: loc.effectiveCode),
                                           count, skipped)
                } else {
                    subStatusText = loc.tr("subscription.status_updated", count)
                }
                subURL = ""
            case .error(let kind, let detail):
                subStatusText = subscriptionErrorText(kind: kind, detail: detail)
            case .updating, .neverUpdated:
                subStatusText = nil
            }
        }
    }

    // MARK: - Actions

    func test(_ server: Server) {
        testingId = server.id
        // VPNManager saves the result on the server (latency + probe,
        // or the failure shown as Unreachable).
        vpn.testServer(server) { _, _, _ in
            testingId = nil
        }
    }

    func autoSelect() {
        autoSelecting = true
        autoSelectMessage = nil
        vpn.autoSelectFastest { winner in
            autoSelecting = false
            if let winner = winner {
                autoSelectMessage = loc.tr("servers.auto_select_done", winner.name)
            } else {
                autoSelectMessage = loc.tr("servers.auto_select_none")
            }
        }
    }

    func refreshSubscription(_ sub: Subscription) {
        subscriptions.refreshSubscription(id: sub.id) { _ in }
    }

}

// MARK: - Export sheet (QR + copyable link)

/// For a server that came from a
/// subscription the sheet has two modes, picked with two chips in the
/// app's chip style: Config (the server's own unbar:// link) or
/// Subscription link (the subscription URL), so another phone can add
/// the whole subscription by scanning instead of typing the link. The
/// QR, the text, the note and Copy all follow the chosen mode.
struct ExportView: View {
    @ObservedObject private var palette = Palette.shared
    var server: Server
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var loc: LocalizationManager
    @Environment(\.presentationMode) private var presentation
    @State private var copied = false
    @State private var showSubscription = false

    private var subscriptionURL: String? {
        guard let id = server.subscriptionId,
              let url = SubscriptionStore.shared.subscription(id: id)?.url,
              !url.isEmpty else { return nil }
        return url
    }

    private var shownText: String? {
        if showSubscription, let url = subscriptionURL { return url }
        return ConfigCodec.exportLink(for: server, settings: settings)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                if subscriptionURL != nil {
                    HStack(spacing: 8) {
                        UnbarChip(loc.tr("servers.qr_mode_config"),
                                  selected: !showSubscription, role: .main) {
                            showSubscription = false
                            copied = false
                        }
                        UnbarChip(loc.tr("subscription.url_label"),
                                  selected: showSubscription, role: .accent) {
                            showSubscription = true
                            copied = false
                        }
                    }
                }
                if let link = shownText {
                    // (Android QrCodeDialog) White 210pt box, inner
                    // radius, the QR centred in it.
                    QRCodeView(text: link, size: 190, padding: 10,
                               cornerRadius: UnbarRadius.inner)
                        .accessibility(label: Text(loc.tr(showSubscription
                            ? "servers.subscription_qr_a11y" : "servers.config_qr_a11y")))
                    Text(link)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal)
                    // Android: "Local SOCKS credentials are never
                    // included..." under a config; the subscription
                    // note under a subscription link.
                    NoteText(loc.tr(showSubscription ? "servers.subscription_qr_note"
                                                     : "servers.export_security_note"))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    HStack(spacing: 12) {
                        Button(action: { presentation.wrappedValue.dismiss() }) {
                            Text(loc.tr("common.close"))
                                .foregroundColor(.primary)
                                .padding(.horizontal, 16)
                                .frame(height: 44)
                        }
                        .buttonStyle(ScaleOnPressStyle())
                        Button(action: {
                            UIPasteboard.general.string = link
                            copied = true
                        }) {
                            Text(copied ? "✓ " + loc.tr("common.copy") : loc.tr("common.copy"))
                                .foregroundColor(palette.onMain)
                                .padding(.horizontal, 24)
                                .frame(height: 44)
                                .background(Capsule().fill(palette.main))
                        }
                        .buttonStyle(ScaleOnPressStyle())
                    }
                } else {
                    Text(loc.tr("common.error"))
                }
                Spacer()
            }
            .padding(.top, 24)
            .navigationBarTitle(loc.tr("servers.export_config_title", server.name), displayMode: .inline)
        }
    }

}


