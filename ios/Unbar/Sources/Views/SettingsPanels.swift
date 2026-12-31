// SettingsPanels.swift — live answer size, path diagnostics,
// geo files row and the network test (split from
// SettingsView.swift; move-only).

import SwiftUI

// MARK: - Live answer size 

/// The answer size Auto is using right now: the largest answer limit
/// Soar has proven on a healthy path (verified, not suspended). Soar
/// sizes each path on its own, starting at 512 and trying larger
/// classes up to 1232, so this can rise while connected. Read from
/// the shared stats snapshot every 3 s; hidden when not connected.
struct LiveAnswerSizeNote: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var loc: LocalizationManager
    @State private var limit = 0
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if limit > 0 {
                Text(loc.tr("settings.dns_answer_size_live", limit))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.main)
            }
        }
        .onAppear(perform: reload)
        .onReceive(timer) { _ in reload() }
    }

    private func reload() {
        guard let data = AppGroup.defaults?.data(forKey: SharedKey.stats),
              let snapshot = StatsSnapshot.decode(data),
              snapshot.state != "stopped" else {
            limit = 0
            return
        }
        limit = snapshot.pathStats
            .filter { $0.verified && !$0.suspended && $0.answerLimit > 0 }
            .map { $0.answerLimit }
            .max() ?? 0
    }
}

// MARK: - Path diagnostics 

/// Path diagnostics: the core's Stats() "pathStats" array, as the
/// extension writes it into the shared stats snapshot, shown per
/// path — state, transport, RTT, loss, window, answer limit and
/// query-name length — with a Copy button for bug reports.
/// Re-read every 3 s while the page is open. Nested radius: 24
/// outer card / 16 padding / 8 inner panels. Numbers and IPs are
/// forced LTR so the Persian layout never mirrors them.
struct PathDiagnosticsPanel: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var loc: LocalizationManager
    @State private var expanded = false
    @State private var paths: [SoarPathStat] = []
    @State private var copied = false
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                copied = false
                if expanded { reload() }
            }) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc.tr("paths.title"))
                            .foregroundColor(.primary)
                        Text(loc.tr("paths.subtitle"))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24, alignment: .center)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ScaleOnPressStyle(pressedScale: 0.98))
            if expanded {
                HStack(alignment: .center, spacing: 12) {
                    Text(paths.isEmpty
                         ? loc.tr("paths.empty")
                         : loc.tr("paths.summary", paths.count, paths.filter { isHealthy($0) }.count))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(action: copyReport) {
                        OutlinedPillLabel(copied ? loc.tr("common.copied") : loc.tr("common.copy"),
                                          systemImage: "doc.on.doc")
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
                ForEach(Array(paths.enumerated()), id: \.offset) { _, path in
                    row(path)
                }
            }
        }
        .padding(.vertical, 4)
        .onReceive(timer) { _ in if expanded { reload() } }
    }

    private func reload() {
        guard let data = AppGroup.defaults?.data(forKey: SharedKey.stats),
              let snapshot = StatsSnapshot.decode(data),
              snapshot.state != "stopped" else {
            paths = []
            return
        }
        paths = snapshot.pathStats
    }

    private func isHealthy(_ p: SoarPathStat) -> Bool {
        // Older extension builds have no "healthy" key: approximate.
        return p.healthy ?? (p.verified && !p.suspended && p.loss < 0.5)
    }

    private func stateKey(_ p: SoarPathStat) -> String {
        if p.suspended { return "paths.state.suspended" }
        if !p.verified { return "paths.state.unverified" }
        return isHealthy(p) ? "paths.state.healthy" : "paths.state.degraded"
    }

    private func stateColor(_ p: SoarPathStat) -> Color {
        if p.suspended || !p.verified { return Palette.shared.accent }
        return isHealthy(p) ? Palette.shared.main : .secondary
    }

    private func row(_ p: SoarPathStat) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(p.resolver.isEmpty ? "—" : p.resolver)
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .environment(\.layoutDirection, .leftToRight)
                Spacer()
                Text(loc.tr(stateKey(p)))
                    .font(.caption.weight(.bold))
                    .foregroundColor(stateColor(p))
            }
            HStack(spacing: 0) {
                metric(loc.tr("paths.transport"), p.transport.isEmpty ? "—" : p.transport)
                metric(loc.tr("paths.rtt"), "\(p.rttMs) ms")
                metric(loc.tr("paths.loss"), String(format: "%.0f%%", locale: Locale(identifier: "en_US_POSIX"), p.loss * 100))
            }
            HStack(spacing: 0) {
                metric(loc.tr("paths.window"), String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), p.window))
                metric(loc.tr("paths.answer_limit"), "\(p.answerLimit)")
                metric(loc.tr("paths.name_len"), "\(p.nameLen)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color("SurfaceVariant").opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.inner, style: .continuous))
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .environment(\.layoutDirection, .leftToRight)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private func copyReport() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard !paths.isEmpty else {
            UIPasteboard.general.string = "Unbar \(version) path diagnostics: no paths"
            copied = true
            return
        }
        var lines = ["Unbar \(version) path diagnostics: \(paths.count) paths, \(paths.filter { isHealthy($0) }.count) healthy"]
        for p in paths {
            let state: String
            if p.suspended { state = "suspended" }
            else if !p.verified { state = "unverified" }
            else { state = isHealthy(p) ? "healthy" : "degraded" }
            lines.append("\(p.resolver) state=\(state) transport=\(p.transport) rtt=\(p.rttMs)ms "
                + String(format: "loss=%.2f window=%.1f", locale: Locale(identifier: "en_US_POSIX"), p.loss, p.window)
                + " answer_limit=\(p.answerLimit) name_len=\(p.nameLen) inflight=\(p.inflight)")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        copied = true
    }
}

// Downloaded Iran geo lists: state and the Update button. The
// lists are not bundled; they download once after the first connect,
// then refresh daily by themselves; this button forces one now. Polls every second while an update runs,
// every 5 s otherwise.
struct GeoFilesRow: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var vpn: VPNManager
    @EnvironmentObject private var loc: LocalizationManager
    @State private var info: GeoFilesInfo?
    @State private var ticks = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(statusLines, id: \.self) { line in
                NoteText(line)
            }
            if let info = info, !info.updating, !info.error.isEmpty {
                Text(loc.tr("settings.geo_files_failed", loc.tr(geoErrorKey(info.errorCode))))
                    .font(.footnote)
                    .foregroundColor(Palette.shared.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: { vpn.updateGeoFiles { info = $0 ?? info } }) {
                OutlinedPillLabel(loc.tr("settings.geo_files_update"))
            }
            .buttonStyle(ScaleOnPressStyle())
            .disabled(info?.updating == true)
        }
        .onAppear { vpn.geoFilesInfo(reload: true) { info = $0 } }
        .onReceive(timer) { _ in
            ticks += 1
            if info?.updating == true || ticks % 5 == 0 {
                vpn.geoFilesInfo { info = $0 ?? info }
            }
        }
    }

    // Version and date of the lists on their own lines, matching Android.
    private var statusLines: [String] {
        guard let info = info else { return [] }
        if info.updating { return [loc.tr("settings.geo_files_updating")] }
        if info.loaded {
            let date = info.updatedAt.map {
                DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .none)
            } ?? "-"
            return [loc.tr("settings.geo_files_version", info.version.isEmpty ? "-" : info.version),
                    loc.tr("settings.geo_files_updated", date)]
        }
        return [loc.tr("settings.geo_files_none")]
    }

    // Short localized reason from the core's error code; the raw text
    // is only in the log.
    private func geoErrorKey(_ code: String) -> String {
        switch code {
        case "timeout": return "settings.geo_error.timeout"
        case "no_network": return "settings.geo_error.no_network"
        case "blocked": return "settings.geo_error.blocked"
        case "bad_file": return "settings.geo_error.bad_file"
        case "storage": return "settings.geo_error.storage"
        default: return "settings.geo_error.unknown"
        }
    }

}

// MARK: - Network test 

/// What gets through on the network the phone is on: plain DNS, DNS
/// reaching the server, a real tunnel handshake. Read-only until the
/// user taps "Use for this network", which saves TCP mode and answer
/// size for this network only (NetworkSettingsStore). While connected
/// the test runs in the extension (outside its own tunnel); while
/// disconnected, in the app.
struct NetworkTestView: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var loc: LocalizationManager
    @EnvironmentObject private var vpn: VPNManager
    @ObservedObject private var model = NetworkTestModel.shared
    @State private var notStarted = false
    @State private var noNetwork = false
    @State private var copied = false
    @State private var saved: NetworkSettingsStore.Entry?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                card {
                    Text(loc.tr("nettest.intro"))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    // (Android) Start is a filled button; while the
                    // test runs, an outlined Stop and a small spinner.
                    HStack(spacing: 8) {
                        if model.running {
                            Button(action: { model.stop(vpn: vpn) }) {
                                OutlinedPillLabel(loc.tr("nettest.stop"))
                            }
                            .buttonStyle(ScaleOnPressStyle())
                            ActivityIndicator(color: Palette.shared.uiMain)
                        } else {
                            Button(action: {
                                model.start(vpn: vpn) { ok in notStarted = !ok }
                            }) {
                                FilledPillLabel(loc.tr("nettest.start"))
                            }
                            .buttonStyle(ScaleOnPressStyle())
                        }
                        Spacer()
                    }
                    if model.running {
                        Text(loc.tr(stageKey))
                            .font(.footnote)
                            .foregroundColor(Palette.shared.main)
                    }
                    if notStarted && !model.running {
                        Text(loc.tr("nettest.not_started"))
                            .font(.footnote)
                            .foregroundColor(Palette.shared.accent)
                    }
                }
                if let r = model.result, !r.running, r.stage > 0 {
                    verdictCard(r)
                }
                if let e = saved {
                    card {
                        Text(loc.tr("nettest.saved", tcpLabel(e.tcpOn), sizeLabel(e.maxAnswer)))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(action: {
                            let key = ResolverHealthStore.shared.currentNetworkKey()
                            NetworkSettingsStore.shared.remove(networkKey: key)
                            NetworkDnsStore.shared.remove(networkKey: key)
                            saved = nil
                        }) {
                            Text(loc.tr("nettest.forget"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(palette.accent)
                                .padding(.horizontal, 10)
                                .frame(height: 48, alignment: .center)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ScaleOnPressStyle())
                    }
                }
                if model.networkDnsSkipped && (model.running || model.result != nil) {
                    // Connected with no network DNS remembered for this
                    // network: say so where its row would be.
                    Text(loc.tr("nettest.network_dns_skipped"))
                        .font(.footnote)
                        .foregroundColor(Palette.shared.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color("Surface"))
                        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.inner, style: .continuous))
                        .hcOutline(cornerRadius: UnbarRadius.inner)
                }
                if let rows = model.result?.rows, !rows.isEmpty {
                    ForEach(rows, id: \.resolver) { row in
                        rowView(row, noServer: model.result?.noServer ?? false)
                    }
                }
            }
            .padding()
        }
        .background(Color("AppBackground"))
        .navigationBarTitle(loc.tr("nettest.title"), displayMode: .inline)
        .onAppear { saved = NetworkSettingsStore.shared.get(networkKey: ResolverHealthStore.shared.currentNetworkKey()) }
    }

    private var stageKey: String {
        switch model.result?.stage ?? 1 {
        case 1: return "nettest.stage1"
        case 2: return "nettest.stage2"
        default: return "nettest.stage3"
        }
    }

    private func tcpLabel(_ on: Bool) -> String { loc.tr(on ? "nettest.tcp_on" : "nettest.tcp_auto") }
    private func sizeLabel(_ v: Int) -> String {
        v == 0 ? loc.tr("nettest.size_auto") : String(format: "%d", locale: Locale(identifier: loc.effectiveCode), v)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UnbarRadius.cardPadding)
            .background(Color("Surface"))
            .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
            .hcOutline(cornerRadius: UnbarRadius.outer)
    }

    private func verdictCard(_ r: NetTestResultModel) -> some View {
        let s = r.summary
        let good = s.verdict == "ok" || s.verdict == "tcp_only"
        let verdictKey: String
        switch s.verdict {
        case "ok": verdictKey = "nettest.verdict.ok"
        case "tcp_only": verdictKey = "nettest.verdict.tcp_only"
        case "zone_blocked": verdictKey = "nettest.verdict.zone_blocked"
        case "dns_blocked": verdictKey = "nettest.verdict.dns_blocked"
        default: verdictKey = "nettest.verdict.no_server"
        }
        // The app's TCP switch offers auto/on; "only" is shown and saved as on.
        let tcpOn = s.recTcpMode == "on" || s.recTcpMode == "only"
        return card {
            Text(loc.tr(verdictKey))
                .font(.subheadline.weight(.bold))
                .foregroundColor(good ? Palette.shared.main : Palette.shared.accent)
            NoteText(loc.tr("nettest.counts", s.tested, s.plainWorks, s.zoneReach, s.verified))
            if s.onlyAaaa { NoteText(loc.tr("nettest.only_aaaa")) }
            if r.canceled {
                Text(loc.tr("nettest.canceled")).font(.footnote).foregroundColor(Palette.shared.accent)
            }
            if s.hasRec {
                Text(loc.tr("nettest.suggest", tcpLabel(tcpOn), sizeLabel(s.recMaxAnswer)))
                    .font(.subheadline)
                if saved?.tcpOn != tcpOn || saved?.maxAnswer != s.recMaxAnswer {
                    Button(action: {
                        if let key = ResolverHealthStore.shared.currentNetworkKey() {
                            NetworkSettingsStore.shared.put(networkKey: key, tcpOn: tcpOn, maxAnswer: s.recMaxAnswer)
                            saved = NetworkSettingsStore.shared.get(networkKey: key)
                            noNetwork = false
                        } else {
                            noNetwork = true
                        }
                    }) {
                        FilledPillLabel(loc.tr("nettest.use"))
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
                if noNetwork {
                    Text(loc.tr("nettest.no_network")).font(.footnote).foregroundColor(Palette.shared.accent)
                }
            }
            // (Android network_test_share) Share report opens the share
            // sheet; Copy report stays beside it (iOS addition).
            HStack(spacing: 8) {
                Button(action: { ShareSheet.share(text: r.report) }) {
                    OutlinedPillLabel(loc.tr("nettest.share_report"), systemImage: "square.and.arrow.up", role: .accent)
                }
                .buttonStyle(ScaleOnPressStyle())
                Button(action: {
                    UIPasteboard.general.string = r.report
                    copied = true
                }) {
                    OutlinedPillLabel(copied ? loc.tr("common.copied") : loc.tr("nettest.copy_report"),
                                      systemImage: "doc.on.doc")
                }
                .buttonStyle(ScaleOnPressStyle())
            }
            NoteText(loc.tr("nettest.report_note"))
        }
    }

    // One resolver: the address (always LTR), then plain DNS, reach to
    // the server and the tunnel, in the app's language and direction.
    private func rowView(_ row: NetTestRowModel, noServer: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: row.resolver)
                    .font(.system(.subheadline, design: .monospaced))
                    .environment(\.layoutDirection, .leftToRight)
                if row.system {
                    Text(loc.tr("nettest.network_dns"))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            Text(loc.tr("nettest.row_plain", st(row.plainUdp), st(row.plainTcp)))
                .font(.footnote)
                .foregroundColor(.secondary)
            if !noServer {
                Text(loc.tr("nettest.row_server", st(row.zoneUdp), st(row.zoneTcp))
                     + (row.zoneAaaa.isEmpty ? "" : loc.tr("nettest.row_aaaa", st(row.zoneAaaa))))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Text(row.verified
                     ? loc.tr("nettest.row_tunnel", row.transport.uppercased(), row.recordType, row.answerLimit, row.tunnelRttMs)
                     : loc.tr("nettest.row_tunnel_none"))
                    .font(.footnote)
                    .foregroundColor(row.verified ? Palette.shared.main : Palette.shared.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color("Surface"))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.inner, style: .continuous))
        .hcOutline(cornerRadius: UnbarRadius.inner)
    }

    // The core's per-query result codes, in the user's language.
    private func st(_ code: String) -> String {
        switch code {
        case "ok": return loc.tr("nettest.st_ok")
        case "timeout": return loc.tr("nettest.st_timeout")
        case "refused": return loc.tr("nettest.st_refused")
        case "servfail": return loc.tr("nettest.st_servfail")
        case "": return loc.tr("nettest.st_none")
        default: return loc.tr("nettest.st_error")
        }
    }
}
