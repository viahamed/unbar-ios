// SettingsSections.swift — the Settings sections and actions
// (split from SettingsView.swift; same type, move-only).

import SwiftUI
import Network

extension SettingsView {

// MARK: - Sections

// Settings Tutorial: the 15
// settings topics, grouped under 6 group headings. Text via loc.tr.
var tutorialSection: some View {
    Section {
        TutorialAccordion(sections: settingsTutorialSections)
    }
}

var settingsTutorialSections: [TutorialSection] {
    [
        TutorialSection(groupTitleKey: "tutorial.settings.group_connection", topics: [
            TutorialTopic(titleKey: "tutorial.settings.vpn.title",
                          bodyKey: "tutorial.settings.vpn.body"),
            TutorialTopic(titleKey: "tutorial.settings.tcp.title",
                          bodyKey: "tutorial.settings.tcp.body"),
            TutorialTopic(titleKey: "tutorial.settings.mtu.title",
                          bodyKey: "tutorial.settings.mtu.body"),
            TutorialTopic(titleKey: "tutorial.settings.answer_size.title",
                          bodyKey: "tutorial.settings.answer_size.body"),
            TutorialTopic(titleKey: "tutorial.settings.nettest.title",
                          bodyKey: "tutorial.settings.nettest.body"),
        ]),
        // Always-on + Kill switch, as two topics, second
        // group like Android's tutorial (same topic order on both).
        TutorialSection(groupTitleKey: "tutorial.settings.group_protection", topics: [
            TutorialTopic(titleKey: "tutorial.settings.always_on.title",
                          bodyKey: "tutorial.settings.always_on.body"),
            TutorialTopic(titleKey: "tutorial.settings.kill_switch.title",
                          bodyKey: "tutorial.settings.kill_switch.body"),
        ]),
        TutorialSection(groupTitleKey: "tutorial.settings.group_resolvers", topics: [
            TutorialTopic(titleKey: "tutorial.settings.resolvers.title",
                          bodyKey: "tutorial.settings.resolvers.body"),
            TutorialTopic(titleKey: "tutorial.settings.test_resolvers.title",
                          bodyKey: "tutorial.settings.test_resolvers.body"),
        ]),
        // Psiphon (1.1.0): its own group after Resolvers, like
        // Android's tutorial. Literal FA/EN text (PsiphonSection).
        TutorialSection(groupTitleKey: nil, topics: [
            TutorialTopic(literalTitle: PsiphonStrings.guideSettingsTitle(loc),
                          literalBody: PsiphonStrings.guideSettingsBody(loc)),
        ]),
        TutorialSection(groupTitleKey: "tutorial.settings.group_proxy_bandwidth", topics: [
            TutorialTopic(titleKey: "tutorial.settings.proxy.title",
                          bodyKey: "tutorial.settings.proxy.body"),
            // Share connection.
            TutorialTopic(titleKey: "tutorial.settings.share.title",
                          bodyKey: "tutorial.settings.share.body"),
            TutorialTopic(titleKey: "tutorial.settings.bandwidth.title",
                          bodyKey: "tutorial.settings.bandwidth.body"),
        ]),
        TutorialSection(groupTitleKey: "tutorial.settings.group_routing", topics: [
            TutorialTopic(titleKey: "tutorial.settings.geo_bypass.title",
                          bodyKey: "tutorial.settings.geo_bypass.body"),
            TutorialTopic(titleKey: "tutorial.settings.bypass_list.title",
                          bodyKey: "tutorial.settings.bypass_list.body"),
        ]),
        // Android's order. Its
        // notification topic is the Live Activity here; its battery
        // topic has no iOS counterpart (iOS has no battery-optimization
        // setting for apps), and per-app routing (Routing group) needs
        // MDM on iOS, so both stay out.
        TutorialSection(groupTitleKey: "tutorial.settings.group_system", topics: [
            TutorialTopic(titleKey: "tutorial.settings.notification.title",
                          bodyKey: "tutorial.settings.notification.body"),
            TutorialTopic(titleKey: "tutorial.settings.history.title",
                          bodyKey: "tutorial.settings.history.body"),
            TutorialTopic(titleKey: "tutorial.settings.appearance.title",
                          bodyKey: "tutorial.settings.appearance.body"),
            TutorialTopic(titleKey: "tutorial.settings.update.title",
                          bodyKey: "tutorial.settings.update.body"),
            TutorialTopic(titleKey: "tutorial.settings.logs.title",
                          bodyKey: "tutorial.settings.logs.body"),
            TutorialTopic(titleKey: "tutorial.settings.paths.title",
                          bodyKey: "tutorial.settings.paths.body"),
            TutorialTopic(titleKey: "tutorial.settings.privacy.title",
                          bodyKey: "tutorial.settings.privacy.body"),
        ]),
    ]
}

var connectionSection: some View {
    Section(header: Text(loc.tr("settings.connection"))) {
        VStack(alignment: .leading, spacing: 8) {
            Text(loc.tr("settings.mode"))
            HStack(spacing: 8) {
                UnbarChip(loc.tr("settings.mode_vpn"),
                          selected: settings.connectionMode == .vpn, role: .main) {
                    settings.connectionMode = .vpn
                }
                UnbarChip(loc.tr("settings.mode_socks"),
                          selected: settings.connectionMode == .socks, role: .accent) {
                    settings.connectionMode = .socks
                }
            }
        }
        if settings.connectionMode == .socks {
            NoteText(loc.tr("settings.socks_note"))
        }
        TCPModeSwitchRow(label: loc.tr("settings.tcp_mode"),
                         isOn: $settings.tcpModeEnabled)
        NoteText(loc.tr("settings.tcp_mode_explanation"))
        VStack(alignment: .leading, spacing: 8) {
            Text(loc.tr("settings.mtu_label"))
            HStack(spacing: 10) {
                mtuChip(0)
                ForEach([1280, 1400, 1500], id: \.self) { value in
                    mtuChip(value)
                }
            }
            // (Android mtu_live) What Auto uses in this session,
            // and the measured next-connection value when it
            // differs or nothing is applied (disconnected/Proxy).
            if settings.mtu == 0 {
                if vpn.isConnected && autoMtuInUse > 0 {
                    Text(loc.tr("settings.mtu_live", autoMtuInUse))
                        .font(.footnote)
                        .foregroundColor(Palette.shared.main)
                }
                if measuredAutoMtu > 0 &&
                    !(vpn.isConnected && measuredAutoMtu == autoMtuInUse) {
                    Text(loc.tr("settings.mtu_next", measuredAutoMtu))
                        .font(.footnote)
                        .foregroundColor(Palette.shared.main)
                }
            }
            NoteText(loc.tr("settings.mtu_explanation"))
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(loc.tr("settings.dns_answer_size_label"))
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(spacing: 8) {
                answerSizeChip(0)
                // Selectable chips: Auto / 512 / 1232. A stored size
                // that is not one of them (legacy 752/992, or a
                // network-test exact class size such as 1136) gets
                // its own selected chip, so the existing choice stays
                // visible; tapping another chip removes it.
                ForEach(answerSizeOptions, id: \.self) { value in
                    answerSizeChip(value)
                }
              }
            }
            // Live size under Auto: what Soar has proven so far.
            if settings.maxAnswer == 0 {
                LiveAnswerSizeNote().environmentObject(loc)
            }
            NoteText(loc.tr("settings.dns_answer_size_explanation"))
            NoteText(loc.tr("settings.connection_footer"))
        }
        // What gets through on this network (read-only test).
        NavigationLink(destination: NetworkTestView()
                        .environmentObject(loc)
                        .environmentObject(vpn)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(loc.tr("nettest.title"))
                NoteText(loc.tr("nettest.explanation"))
            }
        }
    }
}

/// Re-read the applied Auto MTU and refresh the measured
/// next-connection value. While connected the extension owns the
/// measurement (it publishes on start and every path change), so
/// the shared value is read; while disconnected the app measures
/// the active physical interface itself with a one-shot path
/// monitor. Called on Settings appear, foreground return and VPN
/// state change only.
func refreshAutoMtu() {
    autoMtuInUse = AppGroup.defaults?.integer(forKey: SharedFlags.autoMtuInUse) ?? 0
    if vpn.isConnected {
        measuredAutoMtu = AppGroup.defaults?.integer(forKey: SharedFlags.measuredAutoMtu) ?? 0
        return
    }
    let monitor = NWPathMonitor()
    let queue = DispatchQueue(label: "org.breakthebarriers.unbar.mtu-probe")
    monitor.pathUpdateHandler = { path in
        monitor.cancel()
        let name = path.availableInterfaces.first {
            $0.type == .wifi || $0.type == .cellular || $0.type == .wiredEthernet
        }?.name
        let value = path.status == .satisfied
            ? AutoMtu.measured(interfaceName: name) : 0
        DispatchQueue.main.async {
            measuredAutoMtu = value
            AppGroup.defaults?.set(value, forKey: SharedFlags.measuredAutoMtu)
        }
    }
    monitor.start(queue: queue)
}

var answerSizeOptions: [Int] {
    let base = AppSettings.manualMaxAnswerOptions
    let v = settings.maxAnswer
    return (v != 0 && !base.contains(v)) ? (base + [v]).sorted() : base
}

// A number in the app language's digits (Persian digits in fa).
func localizedNumber(_ value: Int) -> String {
    String(format: "%d", locale: Locale(identifier: loc.effectiveCode), value)
}

func mtuChip(_ value: Int) -> some View {
    // Auto is main; a size picked by hand is accent.
    UnbarChip(value == 0 ? loc.tr("settings.mtu_auto") : localizedNumber(value),
              selected: settings.mtu == value,
              role: value == 0 ? .main : .accent) {
        settings.mtu = value
    }
}

// DNS answer-size cap: 0 = Auto,
// 1232 = manual top size, otherwise a stored exact size. Same chip style as MTU, with tighter
// spacing/padding so all options fit one row. Auto-saves on tap (no
// Save button), applies on next connect (logged as such).
func answerSizeChip(_ value: Int) -> some View {
    UnbarChip(value == 0 ? loc.tr("settings.dns_answer_size_auto") : localizedNumber(value),
              selected: settings.maxAnswer == value,
              role: value == 0 ? .main : .accent) {
        settings.maxAnswer = value
        SharedLog.append("DNS answer size set to \(value == 0 ? "Auto" : "\(value)"); applies on next connect", level: .info, tag: "Settings")
    }
}

var resolverSection: some View {
    Section(header: Text(loc.tr("settings.resolvers"))) {
        VStack(alignment: .leading, spacing: 8) {
            Text(loc.tr("settings.resolver_mode"))
            HStack(spacing: 8) {
                // Built-in (Unbar) is main; Custom and Import are accent.
                UnbarChip(loc.tr("settings.resolver_builtin"),
                          selected: settings.resolverMode == .builtIn, role: .main) {
                    settings.resolverMode = .builtIn
                }
                UnbarChip(loc.tr("settings.resolver_custom"),
                          selected: settings.resolverMode == .custom, role: .accent) {
                    settings.resolverMode = .custom
                }
                UnbarChip(loc.tr("settings.resolver_import"),
                          selected: settings.resolverMode == .imported, role: .accent) {
                    settings.resolverMode = .imported
                }
            }
        }
        //: a mode switch clears the displayed
        // scan results — they belong to the other mode.
        .onChange(of: settings.resolverMode) { _ in
            vpn.clearScanResults()
            // each mode shows its own saved pool.
            refreshRemembered()
        }
        // A new Custom list or a new
        // import is a new (empty) pool.
        .onReceive(settings.$customResolvers) { _ in
            DispatchQueue.main.async { refreshRemembered() }
        }
        .onReceive(settings.$importedResolvers) { _ in
            DispatchQueue.main.async { refreshRemembered() }
        }
        if settings.resolverMode == .builtIn {
            NoteText(loc.tr("settings.resolver_builtin_note"))
        } else if settings.resolverMode == .imported {
            //: file card / Replace / View list / Clear and
            // the fix report. The scan row below is shared and
            // unchanged (same 3-stage stepper as Custom).
            ResolverImportView()
        } else {
            TextField(loc.tr("settings.custom_resolvers_label"),
                      text: customBinding)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .keyboardType(.URL)
            //: the count is the EXPANDED number of
            // addresses the scan will probe — a /24 shows 256,
            // not 1 — so a range never reads as a single IP.
            Text(loc.tr("settings.custom_resolvers_count", ResolverNormalization.expandedResolverCount(customText)))
                .font(.footnote)
                .foregroundColor(.secondary)
            if !droppedCustom.isEmpty {
                Text(loc.tr("settings.custom_resolvers_ignored",
                            droppedCustom.joined(separator: ", ")))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            //: warn about ranges too large to scan
            // (>4096 addresses, prefix < /20) — the core skips
            // them, so say so instead of letting the scan run
            // on nothing.
            if !oversizeCustom.isEmpty {
                Text(loc.tr("settings.custom_resolvers_range_too_large",
                            oversizeCustom.joined(separator: ", ")))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Android: the format note, then the CIDR note.
            NoteText(loc.tr("settings.custom_resolvers_format_note"))
            NoteText(loc.tr("settings.custom_resolvers_cidr_note"))
        }
        testResolversRow
        rememberedSection
        NoteText(loc.tr("settings.connection_footer"))
    }
}

/// The custom field's binding: every keystroke updates the local
/// text and (re)starts the 3s save debounce; the field itself is
/// never written back to.
var customBinding: Binding<String> {
    Binding(get: { customText }, set: { newValue in
        customText = newValue
        scheduleCustomSave()
    })
}

/// The field's entries normalization drops, shown as a warning
/// instead of being dropped silently.
var droppedCustom: [String] {
    return ResolverNormalization.droppedResolverTokens(customText)
}

/// The field's ranges too large to scan (>4096 addresses),
/// shown as a warning instead of being skipped silently.
var oversizeCustom: [String] {
    return ResolverNormalization.oversizeResolverRanges(customText)
}

///: one "Scan over" chip — same look as the MTU chips
/// (34pt capsule, text centred, blue only). Locked while a scan
/// runs (the running scan keeps the mode it started with).
func scanOverChip(udpTcp: Bool) -> some View {
    // UDP is main; UDP + TCP is accent.
    UnbarChip(udpTcp ? "UDP + TCP" : "UDP",
              selected: settings.scanUdpTcp == udpTcp,
              role: udpTcp ? .accent : .main) {
        if !scanInProgress { settings.scanUdpTcp = udpTcp }
    }
}

///: the list the core will expand — Custom / Import only.
var checkListCsv: String {
    return settings.resolverMode == .builtIn ? "" : settings.effectiveResolvers
}

///: recompute the core's list check off the main thread.
func refreshListCheck() {
    let csv = checkListCsv
    guard !csv.isEmpty else {
        listCheck = nil
        return
    }
    DispatchQueue.global(qos: .userInitiated).async {
        let result = VPNManager.checkResolverList(csv)
        DispatchQueue.main.async {
            // Drop a stale answer if the list changed meanwhile.
            if csv == checkListCsv { listCheck = result }
        }
    }
}

var testResolversRow: some View {
    VStack(alignment: .leading, spacing: 8) {
        //: scan transport, above the Scan button. UDP is the
        // classic scan; UDP + TCP also keeps resolvers that answer
        // only over TCP/53 (the scan takes longer). Auto-saves.
        Text(loc.tr("settings.scan_over"))
        HStack(spacing: 10) {
            scanOverChip(udpTcp: false)
            scanOverChip(udpTcp: true)
        }
        NoteText(loc.tr("settings.scan_over_note"))
        //: Pause / Resume sit next to Stop while a scan
        // runs. Stop cancels the scan (partial results kept);
        // Pause holds it and
        // Resume continues it — the button flips between Pause and
        // Resume from vpn.scanPaused, so only one is ever shown.
        HStack(spacing: 8) {
            // Scan / Stop (1.1.0): one button, same design and main
            // colour in both states — only the word changes.
            Button(action: {
                if scanInProgress { vpn.stopScan() } else { testResolvers() }
            }) {
                OutlinedPillLabel(loc.tr(scanInProgress
                    ? "settings.stop_scan" : "settings.test_resolvers"))
            }
            .buttonStyle(ScaleOnPressStyle())
            .disabled(!scanInProgress && (isTestingResolvers || vpn.testScanRunning))
            if scanInProgress {
                if vpn.scanPaused {
                    Button(action: { vpn.resumeScan() }) {
                        OutlinedPillLabel(loc.tr("settings.resume_scan"))
                    }
                    .buttonStyle(ScaleOnPressStyle())
                } else {
                    Button(action: { vpn.pauseScan() }) {
                        OutlinedPillLabel(loc.tr("settings.pause_scan"))
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
            }
        }
        // B1 stepper: appears when a scan starts, stays visible
        // during the scan, and shows all 3 stages done after it
        // completes. The old spinner + "Testing…" next to the
        // button and the verified/responding lines are replaced by
        // the stepper's live stage stats.
        if scanInProgress || scanFinished {
            scanStepper
        }
        //: pre-scan check with the core's own expansion
        // (CoreCheckResolverList, no tunnel): how many resolvers the
        // Custom / Import list gives and what is left out (ranges
        // wider than /20, 5000 cap). The core's warning lines are
        // English and name the exact ranges: shown LTR as details.
        if settings.resolverMode != .builtIn, let check = listCheck {
            NoteText(loc.tr("settings.resolver_list_check_count", check.count))
            if check.dropped > 0 {
                Text(loc.tr("settings.resolver_list_check_dropped", check.dropped))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(check.warnings.prefix(5).enumerated()), id: \.offset) { _, w in
                        Text(w)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        //: the core reports resolver-list entries it could
        // not use — CIDR ranges larger than /20 are skipped and the
        // expanded list is capped at 5000 (Stats()
        // "resolverListDropped"). Custom / Import only, and only when
        // the pre-scan check above is unavailable (it says the same).
        if settings.resolverMode != .builtIn && vpn.scanListDropped > 0 && listCheck == nil {
            Text(loc.tr("settings.resolver_list_trimmed_warning", vpn.scanListDropped))
                .font(.footnote)
                .foregroundColor(Palette.shared.accent)
        }
    }
    .onAppear(perform: refreshListCheck)
    .onChange(of: checkListCsv) { _ in refreshListCheck() }
}

// MARK: - B1 scan stepper

/// Scan-stage state, derived from the observed scan state only:
///
/// - stage 1 is ACTIVE while a scan runs, DONE after it completes;
/// - stage 2 is DONE once the verified count is known after the scan;
/// - stage 3 is DONE once the remembered list is updated after the scan;
/// - all PENDING before any scan.
///
/// Stages 2 and 3 complete quickly after stage 1 — that is the real
/// behavior; stage 1 is the long live part.
enum ScanStageStatus {
    case pending, active, done
}

var scanInProgress: Bool {
    isTestingResolvers || vpn.testScanRunning
}

///: per-stage states follow REAL progress, not just
/// "scan running / scan done" — the 1.0.35 field report was that
/// the scan looked stuck on stage 1 (spinner) and then suddenly
/// jumped to all-done with the verified count. Stage 1 is DONE
/// as soon as tested reaches total (stage 1 finished), even
/// while the scan still runs (stage 2 vetting). Stage 2 is
/// ACTIVE while stage 1 is done and the scan still runs — its
/// count is live now (the Go core publishes scanVerified on
/// every vet poll).
var stage1Done: Bool {
    scanFinished || (vpn.scanTotalCount > 0 && vpn.scanTestedCount >= vpn.scanTotalCount)
}

var stage1Status: ScanStageStatus {
    if stage1Done { return .done }
    if scanInProgress { return .active }
    return .pending
}

var stage2Status: ScanStageStatus {
    if scanFinished { return .done }
    if stage1Done && scanInProgress { return .active }
    return .pending
}

var stage3Status: ScanStageStatus {
    scanFinished ? .done : .pending
}

/// Stage 1 live stats: probes completed / total, plus how many
/// answered so far (shown once any have responded).
var stage1Details: [String] {
    var details = [loc.tr("settings.scan_tested", vpn.scanTestedCount, vpn.scanTotalCount)]
    if vpn.scanRespondingCount > 0 {
        details.append(loc.tr("settings.resolvers_responding", vpn.scanRespondingCount))
    }
    return details
}

/// Stage 2 live stats: the Soar-verified count.: shown
/// live while vetting runs (the Go core publishes the verified
/// list on every vet poll), not only once the scan has finished.
var stage2Details: [String] {
    guard stage2Status != .pending else { return [] }
    return [loc.tr("settings.resolvers_verified", vpn.scanVerifiedCount)]
}

/// Stage 3 live stats: how many healthy resolvers were saved to
/// the remembered list after the scan.
var stage3Details: [String] {
    guard scanFinished else { return [] }
    return [loc.tr("settings.scan_saved", remembered.count)]
}

/// The vertical stepper, minimal style (approved 2026-11-20):
/// a 1pt line, tiny markers (9pt hollow blue dot pending, 13pt
/// orange check done, 12pt orange spinner active), no card
/// behind the timeline, compact text and airy spacing. Blue +
/// orange only — a completed stage gets an ORANGE checkmark,
/// never green; the current stage is highlighted with a spinner.
var scanStepper: some View {
    VStack(alignment: .leading, spacing: 0) {
        scanStageRow(titleKey: "settings.scan_stage1_title",
                     status: stage1Status, details: stage1Details)
        scanStageConnector(done: stage1Status == .done)
        scanStageRow(titleKey: "settings.scan_stage2_title",
                     status: stage2Status, details: stage2Details)
        scanStageConnector(done: stage2Status == .done)
        scanStageRow(titleKey: "settings.scan_stage3_title",
                     status: stage3Status, details: stage3Details)
    }
    .padding(.vertical, 4)
}

func scanStageRow(titleKey: String,
                          status: ScanStageStatus, details: [String]) -> some View {
    HStack(alignment: .top, spacing: 10) {
        scanStageIcon(status: status)
        VStack(alignment: .leading, spacing: 2) {
            Text(loc.tr(titleKey))
                .font(.system(size: 13, weight: status == .pending ? .regular : .medium))
                .foregroundColor(status == .pending ? .secondary : .primary)
            ForEach(details, id: \.self) { detail in
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        Spacer()
    }
}

func scanStageIcon(status: ScanStageStatus) -> some View {
    // Tiny markers centred in a 13pt column (the largest marker,
    // the check, is 13pt). No filled circle behind the check and
    // no number in the pending dot — just the dot itself.
    ZStack {
        switch status {
        case .done:
            // Orange checkmark, never green.
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Palette.shared.accent)
        case .active:
            // Small orange spinner (medium style is 20pt; 0.6x = 12pt).
            ActivityIndicator(color: Palette.shared.uiAccent)
                .scaleEffect(0.6)
        case .pending:
            Circle()
                .strokeBorder(Palette.shared.main.opacity(0.5), lineWidth: 1)
                .frame(width: 9, height: 9)
        }
    }
    .frame(width: 13, height: 13)
}

func scanStageConnector(done: Bool) -> some View {
    Rectangle()
        .fill(Palette.shared.main.opacity(done ? 0.5 : 0.25))
        .frame(width: 1, height: 24)
        // Centered under the 13pt marker column (13 / 2 - 1 / 2 = 6).
        .padding(.leading, 6)
        .padding(.vertical, 2)
}

var rememberedSection: some View {
    Group {
        //: every mode shows its own
        // pool — Custom and Import keep the resolvers a scan verified
        // from their list, in the same box as Built-in.
        if !remembered.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                // (Android ResolversHealthSection) Title with Copy all
                // on the same row; "N resolvers passed the check" (the
                // live verified count, else the pool size); the best
                // SEED_COUNT (24) rows, 5 visible and the rest
                // scrolling; "and N more saved" under the box. Copy all
                // still copies the whole pool.
                HStack(alignment: .center) {
                    Text(loc.tr("settings.remembered_resolvers_title"))
                        .font(.headline)
                    Spacer()
                    Button(action: copyAllRemembered) {
                        OutlinedPillLabel(loc.tr("settings.copy_all_resolvers", remembered.count))
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
                Text(loc.tr("settings.resolvers_spread_note", spreadCount))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(remembered.prefix(ResolverHealthStore.seedCount)), id: \.addr) { entry in
                            rememberedRow(entry)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .frame(height: 132)
                // Nested radius: outer card radius minus its padding.
                .background(RoundedRectangle(cornerRadius: UnbarRadius.inner, style: .continuous)
                    .fill(Color("SurfaceVariant").opacity(0.5)))
                if remembered.count > ResolverHealthStore.seedCount {
                    Text(loc.tr("settings.remembered_resolvers_more", remembered.count - ResolverHealthStore.seedCount))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}

/// (Android) The live verified count when a session reports one, else
/// the saved pool's size.
var spreadCount: Int {
    let live = StatsStore.shared.verifiedCount
    return live > 0 ? live : remembered.count
}

func rememberedRow(_ entry: RememberedResolver) -> some View {
    Button(action: {
        UIPasteboard.general.string = entry.addr
    }) {
        HStack {
            Text(entry.addr)
                .font(.subheadline)
                .foregroundColor(.primary)
            //: transport tag between ip:port and the ping.
            transportTag(entry.transport)
            Spacer()
            Text("\(entry.rttMs) ms")
                .font(.caption)
                .foregroundColor(.secondary)
            Image(systemName: "doc.on.doc")
                .font(.caption)
                .foregroundColor(Palette.shared.main)
        }
        // The row is numbers + an IP (mathematical, left-to-right): forced LTR
        // so the Persian RTL locale neither mirrors the row nor reverses the IP.
        .environment(\.layoutDirection, .leftToRight)
    }
    .buttonStyle(ScaleOnPressStyle())
}

///: small transport tag on a remembered row — "UDP" on a
/// blue container, "TCP" on an orange container, "UDP·TCP" blue
/// container with orange text (blue and orange only). Unknown
/// (entries saved before 1.0.3) shows nothing. Pill radius 8,
/// text centred.
@ViewBuilder
func transportTag(_ transport: String?) -> some View {
    switch (transport ?? "").lowercased().replacingOccurrences(of: " ", with: "") {
    case "udp":
        tagPill("UDP", fill: Palette.shared.main.opacity(0.16), text: Palette.shared.main)
    case "tcp":
        tagPill("TCP", fill: Palette.shared.accent.opacity(0.20), text: Palette.shared.accent)
    case "udp+tcp", "tcp+udp":
        tagPill("UDP·TCP", fill: Palette.shared.main.opacity(0.16), text: Palette.shared.accent)
    default:
        EmptyView()
    }
}

func tagPill(_ label: String, fill: Color, text: Color) -> some View {
    Text(label)
        .font(.system(size: 11, weight: .semibold))
        .lineLimit(1)
        .multilineTextAlignment(.center)
        .foregroundColor(text)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
}

var proxySection: some View {
    Section(header: Text(loc.tr("settings.proxy"))) {
        HStack {
            Text(loc.tr("settings.proxy_port"))
            Spacer()
            TextField("1080", text: $socksPortText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
        }
        // Authentication is opt-in
        // behind a switch, on when credentials are saved. Off = no
        // username/password: the two fields fold away (250 ms ease) and,
        // once the fold has finished, the credentials are cleared and
        // saved — clearing them mid-animation made the page jump.
        TCPModeSwitchRow(label: loc.tr("settings.socks_auth_label"),
                         subtitle: loc.tr("settings.socks_auth_subtitle"),
                         isOn: socksAuthBinding)
        if socksAuthOn {
            TextField(loc.tr("settings.proxy_username"), text: $settings.socksUsername)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .transition(.opacity)
            SecureField(loc.tr("settings.proxy_password"), text: $socksPassword)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .transition(.opacity)
            // (Android) A password without a username is ignored.
            if !socksPassword.trimmingCharacters(in: .whitespaces).isEmpty
                && settings.socksUsername.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(loc.tr("settings.socks_password_needs_username"))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

var socksAuthBinding: Binding<Bool> {
    Binding(get: { socksAuthOn }, set: { on in
        withAnimation(.easeInOut(duration: 0.25)) {
            socksAuthOn = on
        }
        guard !on else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // Switched back on during the fold: keep what is there.
            guard !socksAuthOn else { return }
            if !settings.socksUsername.isEmpty {
                settings.socksUsername = ""
            }
            if !socksPassword.isEmpty || !KeychainHelper.shared.socksPassword().isEmpty {
                socksPassword = ""
                KeychainHelper.shared.setSocksPassword("")
            }
        }
    })
}

var bandwidthSection: some View {
    // (Android) Two number fields, KB/s, 0 = unlimited; saved as typed.
    Section(header: Text(loc.tr("settings.bandwidth"))) {
        labeledNumberField(loc.tr("settings.bandwidth_up"), text: $bandwidthUpText) { v in
            settings.bandwidthUpKBps = v
        }
        labeledNumberField(loc.tr("settings.bandwidth_down"), text: $bandwidthDownText) { v in
            settings.bandwidthDownKBps = v
        }
    }
}

func labeledNumberField(_ label: String, text: Binding<String>,
                                onValue: @escaping (Int) -> Void) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(label)
            .font(.footnote)
            .foregroundColor(.secondary)
        TextField("0", text: Binding(get: { text.wrappedValue }, set: { new in
            let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(6))
            text.wrappedValue = digits
            onValue(Int(digits) ?? 0)
        }))
        .keyboardType(.numberPad)
    }
}

var routingSection: some View {
    Section(header: Text(loc.tr("settings.routing"))) {
        // The app's own switch — never the system Toggle.
        TCPModeSwitchRow(label: loc.tr("settings.geo_bypass"), isOn: $settings.geoBypass)
        // The cost of this being on, in plain
        // words, right under the switch.
        NoteText(loc.tr("settings.geo_bypass_warning"))
        GeoFilesRow()
        // (Android) Custom bypass list: one domain or IP per line
        // (commas also work); saved as the core's comma list.
        VStack(alignment: .leading, spacing: 4) {
            Text(loc.tr("settings.bypass_placeholder"))
                .font(.footnote)
                .foregroundColor(.secondary)
            TextEditor(text: Binding(get: { bypassText }, set: { new in
                bypassText = new
                settings.bypassDomains = Self.bypassList(new).joined(separator: ",")
            }))
            .autocapitalization(.none)
            .disableAutocorrection(true)
            .frame(minHeight: 66, maxHeight: 110)
        }
        // Android shows Per-app routing here (VPN mode); on iOS it needs
        // enterprise management, so a note stands in for it.
        if settings.connectionMode == .vpn {
            NoteText(loc.tr("settings.system_footer"))
        }
    }
}

/// Android parseLines: split on new lines and commas, trim, drop
/// empties and duplicates.
static func bypassList(_ raw: String) -> [String] {
    raw.components(separatedBy: CharacterSet(charactersIn: "\n,"))
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .distinctPreservingOrder()
}

static func bypassLines(_ stored: String) -> String {
    bypassList(stored).joined(separator: "\n")
}

// Protection: Always-on (on-demand VPN, key kept) and
// the Kill switch, each with a one-line explanation under it.
var protectionSection: some View {
    Section(header: Text(loc.tr("settings.protection")),
            footer: Text(loc.tr("settings.protection_footer"))) {
        // Same rows as TCP Mode: the app's blue TCPModeSwitchRow
        // (never the stock green/grey Toggle) with its NoteText under it.
        TCPModeSwitchRow(label: loc.tr("settings.on_demand"),
                         isOn: $settings.onDemandEnabled)
        NoteText(loc.tr("settings.on_demand_hint"))
        TCPModeSwitchRow(label: loc.tr("settings.kill_switch"),
                         isOn: $settings.killSwitch)
        NoteText(loc.tr("settings.kill_switch_hint"))
    }
}

// (Android AppearanceSection) Language and theme as chips.
var appearanceSection: some View {
    Section(header: Text(loc.tr("settings.appearance_section"))) {
        VStack(alignment: .leading, spacing: 8) {
            Text("Language / زبان")
                .font(.footnote)
            HStack(spacing: 8) {
                choiceChip(loc.tr("settings.language_system"), selected: settings.language == .system, role: .main) {
                    settings.language = .system
                }
                choiceChip("English", selected: settings.language == .en, role: .accent) {
                    settings.language = .en
                }
                choiceChip("فارسی", selected: settings.language == .fa, role: .accent) {
                    settings.language = .fa
                }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(loc.tr("settings.appearance"))
                .font(.footnote)
            HStack(spacing: 8) {
                choiceChip(loc.tr("settings.appearance_system"), selected: settings.appearance == .system, role: .main) {
                    settings.appearance = .system
                }
                choiceChip(loc.tr("settings.appearance_light"), selected: settings.appearance == .light, role: .accent) {
                    settings.appearance = .light
                }
                choiceChip(loc.tr("settings.appearance_dark"), selected: settings.appearance == .dark, role: .accent) {
                    settings.appearance = .dark
                }
            }
            // High contrast (1.1.1): its own row, the label is long in
            // both languages. iOS 17+ only (see ThemeManager).
            if ThemeManager.highContrastAvailable {
                HStack(spacing: 8) {
                    choiceChip(loc.tr("settings.appearance_high_contrast"),
                               selected: settings.appearance == .highContrast, role: .accent) {
                        settings.appearance = .highContrast
                    }
                }
            }
        }
        // Personalization: the two palette colours. Each circle
        // opens its picker; reset returns both to the Unbar colours.
        VStack(alignment: .leading, spacing: 8) {
            Text(loc.tr("settings.colors"))
                .font(.footnote)
            HStack(alignment: .center, spacing: 18) {
                colorCircle(role: .main, title: loc.tr("settings.color_main")) {
                    editingMainColor = true
                }
                colorCircle(role: .accent, title: loc.tr("settings.color_accent")) {
                    editingAccentColor = true
                }
                Spacer(minLength: 0)
                if !settings.customMainColor.isEmpty || !settings.customAccentColor.isEmpty {
                    Button(action: {
                        settings.customMainColor = ""
                        settings.customAccentColor = ""
                        WidgetState.reload()
                    }) {
                        Text(loc.tr("settings.colors_reset"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(palette.accent)
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
            }
        }
    }
    .onReceive(settings.$language) { _ in
        // Apply the language immediately; strings reload through
        // the LocalizationManager.
        LocalizationManager.shared.language = settings.language
    }
    .onReceive(settings.$appearance) { _ in
        ThemeManager.shared.appearance = settings.appearance
    }
}

func colorCircle(role: PaletteRole, title: String,
                         action: @escaping () -> Void) -> some View {
    Button(action: action) {
        VStack(alignment: .center, spacing: 4) {
            Circle()
                .fill(palette.color(role))
                .frame(width: 40, height: 40)
                .overlay(Circle().stroke(Color("Outline"), lineWidth: 1))
            Text(title)
                .font(.caption)
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(ScaleOnPressStyle())
}

/// The app's chip (same look as the MTU chips): blue filled when
/// selected, blue outline otherwise; 34pt, text centred.
func choiceChip(_ title: String, selected: Bool, role: PaletteRole,
                        action: @escaping () -> Void) -> some View {
    UnbarChip(title, selected: selected, role: role, action: action)
}

var backupSection: some View {
    Section(header: Text(loc.tr("backup.section"))) {
        HStack(spacing: 8) {
            Button(action: { showBackupExportConfirm = true }) {
                OutlinedPillLabel(loc.tr("backup.export"), role: .accent)
            }
            .buttonStyle(ScaleOnPressStyle())
            Button(action: { showBackupImportPicker = true }) {
                OutlinedPillLabel(loc.tr("backup.import"), role: .accent)
            }
            .buttonStyle(ScaleOnPressStyle())
        }
        NoteText(loc.tr("backup.note"))
    }
}

/// Reads a picked backup file; the restore itself waits for the
/// confirmation dialog.
func readBackup(_ url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
        if scoped { url.stopAccessingSecurityScopedResource() }
    }
    guard let data = try? Data(contentsOf: url),
          let backup = BackupService.decode(data) else {
        showBackupError = true
        return
    }
    pendingBackup = backup
    showBackupRestoreConfirm = true
}

var supportSection: some View {
    Section(header: Text(loc.tr("settings.section_diagnostics"))) {
        // The Live
        // Activity stands in for Android's notification.
        TCPModeSwitchRow(label: loc.tr("settings.speeds_in_live_activity"),
                         isOn: $settings.showSpeedsInLiveActivity)
        // Diagnostic logs: the
        // detailed lines (Stats, stream closes); while on, a logs
        // button also shows at the top of Home.
        TCPModeSwitchRow(label: loc.tr("settings.diagnostic_logs"),
                         subtitle: loc.tr("settings.diagnostic_logs_note"),
                         isOn: $settings.diagnosticLogs)
        // Android order: View logs, then History.
        NavigationLink(destination: LogsView().environmentObject(loc)) {
            Text(loc.tr("settings.logs"))
        }
        NavigationLink(destination: HistoryView().environmentObject(loc)) {
            Text(loc.tr("settings.history"))
        }
        //: live per-path
        // diagnostics inline, collapsed by default: title + subtitle and
        // a chevron; open, the summary with Copy and one panel per path.
        PathDiagnosticsPanel().environmentObject(loc)
        // Check for update (Android: last row of System & diagnostics):
        // one tap checks GitHub Releases for a newer build. While a
        // check runs the row is disabled and shows a spinner.
        Button(action: startUpdateCheck) {
            HStack {
                Text(loc.tr("update.check"))
                Spacer()
                if updateChecking {
                    ActivityIndicator()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .buttonStyle(ScaleOnPressStyle(tinted: true))
        .disabled(updateChecking)
    }
}

// MARK: - Actions

/// 3s debounce: every keystroke cancels the pending save and
/// restarts the clock; the save writes the raw text and the
/// snapshot normalizes it, without ever touching the field.
func scheduleCustomSave() {
    customSaveWorkItem?.cancel()
    let work = DispatchWorkItem { [customText] in
        settings.customResolvers = customText
    }
    customSaveWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
}

func testResolvers() {
    guard !isTestingResolvers && !vpn.testScanRunning else { return }
    isTestingResolvers = true
    scanFinished = false
    vpn.testResolvers { _ in
        isTestingResolvers = false
        scanFinished = true
        refreshRemembered()
    }
}

/// One check per tap, no retries: the result is a notice alert,
/// or the update dialog when a newer release exists.
func startUpdateCheck() {
    guard !updateChecking else { return }
    updateChecking = true
    AppUpdateChecker.checkForUpdate(currentVersion: appVersion()) { result in
        updateChecking = false
        switch result {
        case .upToDate:
            updateNoticeTitle = loc.tr("update.check")
            updateNoticeMessage = loc.tr("update.latest")
            showUpdateAlert = true
        case .failed(let kind):
            updateNoticeTitle = loc.tr("common.error")
            switch kind {
            case .noPage:
                updateNoticeMessage = loc.tr("update.no_page")
            default:
                updateNoticeMessage = loc.tr("update.check_failed")
            }
            showUpdateAlert = true
        case .available(let release):
            updateRelease = release
            showUpdateAlert = true
        }
    }
}

/// The installed version name, from the bundle — the same value
/// the About screen shows (without the build number).
func appVersion() -> String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
}

/// The update dialog's message: the new version, then the release
/// notes. Notes are capped at 500 characters — the full notes are
/// on the release page the dialog opens.
var updateDialogMessage: String {
    guard let release = updateRelease else { return "" }
    var message = loc.tr("update.available_body", release.version)
    if !release.notes.isEmpty {
        let shown = release.notes.count > 500
            ? String(release.notes.prefix(500)) + "…"
            : release.notes
        message += "\n\n" + shown
    }
    return message
}

func refreshRemembered() {
    remembered = settings.poolStore.load()
}

func copyAllRemembered() {
    UIPasteboard.general.string = remembered.map { $0.addr }.joined(separator: ", ")
}

// MARK: - Save

func save() {
    customSaveWorkItem?.cancel()
    settings.customResolvers = customText
    if let port = Int(socksPortText), port > 0, port <= 65535 {
        settings.socksPort = port
    }
    KeychainHelper.shared.setSocksPassword(socksPassword)
    settings.save()
    // Writes the Always-on (on-demand) and Kill switch choices into
    // the saved VPN configuration without reconnecting; other changes
    // apply on next connect.
    vpn.applySettings()
}

}
