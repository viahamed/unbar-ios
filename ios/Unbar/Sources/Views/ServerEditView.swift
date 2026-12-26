// ServerEditView.swift — add or edit a server.
//
// Fields: name, zone, server public key (base64 of 32 bytes). The key
// is a public key, not a secret. A Test button verifies the tunnel
// before saving.

import SwiftUI

struct ServerEditView: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var vpn: VPNManager
    @EnvironmentObject private var loc: LocalizationManager
    @Environment(\.presentationMode) private var presentationMode

    private var existing: Server?

    /// When set (the Add sheet's manual page), the leading bar item
    /// is "< Back" to the sheet's cards instead of Cancel.
    private var onBack: (() -> Void)?

    @State private var name: String
    @State private var zone: String
    @State private var serverKey: String
    @State private var testState: TestState = .idle

    private enum TestState: Equatable {
        case idle
        case testing
        case ok(Int)
        case failed(String)
    }

    @State private var testProbe: String?
    @State private var showAddConfirm = false

    init(server: Server?, onBack: (() -> Void)? = nil) {
        self.existing = server
        self.onBack = onBack
        _name = State(initialValue: server?.name ?? "")
        _zone = State(initialValue: server?.zone ?? "")
        _serverKey = State(initialValue: server?.serverKeyB64 ?? "")
    }

    private var draft: Server {
        // Preserve the fields the form does not edit (Android keeps them
        // via existing.copy): a subscription server must stay linked to
        // its subscription, and the last test result survives an edit
        // that does not re-test.
        return Server(id: existing?.id ?? UUID(),
                      name: name.trimmingCharacters(in: .whitespaces),
                      zone: zone.trimmingCharacters(in: .whitespaces),
                      serverKeyB64: serverKey.trimmingCharacters(in: .whitespaces),
                      lastLatencyMs: existing?.lastLatencyMs,
                      lastTestError: existing?.lastTestError,
                      subscriptionId: existing?.subscriptionId,
                      lastLatencyProbe: existing?.lastLatencyProbe)
    }

    /// The first entry error (zone, then key, then duplicate), or nil.
    private var validationError: String? {
        return ServerValidation.validateEntry(
            servers: settings.servers,
            excludeId: existing?.id,
            zone: zone,
            publicKeyB64: serverKey)
    }

    private var canSave: Bool {
        return !draft.name.isEmpty && validationError == nil
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(loc.tr("server_edit.section"))) {
                    TextField(loc.tr("server_edit.name"), text: $name)
                    TextField(loc.tr("server_edit.zone"), text: $zone)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                    TextField(loc.tr("server_edit.key"), text: $serverKey)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    NoteText(loc.tr("server_edit.key_hint"))
                }
                Section {
                    Button(action: test) {
                        HStack {
                            Text(loc.tr("server_edit.test"))
                            Spacer()
                            if testState == .testing {
                                ActivityIndicator()
                            }
                        }
                    }
                    .buttonStyle(ScaleOnPressStyle(tinted: true))
                    .disabled(!draft.isValid || testState == .testing)
                    switch testState {
                    case .ok(let ms):
                        Text(loc.tr("server_edit.test_ok", ms))
                            .foregroundColor(Palette.shared.main)
                    case .failed(let message):
                        Text(message)
                            .foregroundColor(Palette.shared.accent)
                    case .idle, .testing:
                        EmptyView()
                    }
                }
                if let error = validationError, (!zone.isEmpty || !serverKey.isEmpty) {
                    Section {
                        NoteText(error)
                    }
                }
            }
            .navigationBarTitle(existing == nil ? loc.tr("server_edit.add_title")
                : loc.tr("server_edit.edit_title"), displayMode: .inline)
            .navigationBarItems(
                leading: leadingBarButton,
                trailing: Button(action: save) {
                    Text(loc.tr("common.save"))
                        .foregroundColor(palette.main)
                }
                .disabled(!canSave)
            )
            .unbarDialog(isPresented: $showAddConfirm,
                         title: loc.tr("servers.import_confirm_title"),
                         message: [
                             loc.tr("servers.import_confirm_server", draft.name),
                             loc.tr("servers.import_confirm_zone", draft.zone),
                             loc.tr("servers.import_confirm_key_fingerprint", draft.keyFingerprint),
                         ].joined(separator: "\n\n"),
                         primaryTitle: loc.tr("servers.import_confirm_add"),
                         primaryRole: .accent,
                         primaryAction: { performSave() },
                         secondaryTitle: loc.tr("common.cancel"),
                         secondaryAction: {})
        }
    }

    private var leadingBarButton: some View {
        Group {
            if let onBack = onBack {
                Button(action: onBack) {
                    Text(loc.tr("common.back"))
                        .foregroundColor(.primary)
                }
            } else {
                Button(action: { presentationMode.wrappedValue.dismiss() }) {
                    Text(loc.tr("common.cancel"))
                        .foregroundColor(.primary)
                }
            }
        }
    }

    private func test() {
        testState = .testing
        vpn.testServer(draft) { latency, error, probe in
            testProbe = probe
            if let latency = latency {
                testState = .ok(latency)
            } else {
                testState = .failed(error ?? loc.tr("common.error"))
            }
        }
    }

    private func save() {
        // Confirm before adding a new server; edits save directly.
        if existing == nil {
            showAddConfirm = true
            return
        }
        performSave()
    }

    private func performSave() {
        var server = draft
        if case .ok(let ms) = testState {
            server.lastLatencyMs = ms
            server.lastTestError = ""
            server.lastLatencyProbe = testProbe
        }
        if existing == nil {
            settings.addServer(server)
        } else {
            settings.updateServer(server)
        }
        presentationMode.wrappedValue.dismiss()
    }
}
