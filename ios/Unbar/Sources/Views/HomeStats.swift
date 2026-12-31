// HomeStats.swift — the Home stat cards and scan stepper
// (split from HomeView.swift; same type, move-only).

import SwiftUI

extension HomeView {
// MARK: - Stats

var statsGrid: some View {
    VStack(spacing: 12) {
        HStack(spacing: 12) {
            StatCard(title: loc.tr("home.download"),
                     value: StatsStore.formatSpeed(stats.downSpeedBps),
                     icon: "arrow.down")
            StatCard(title: loc.tr("home.upload"),
                     value: StatsStore.formatSpeed(stats.upSpeedBps),
                     icon: "arrow.up")
        }
        HStack(spacing: 12) {
            StatCard(title: loc.tr("home.latency"),
                     value: vpn.isConnected ? StatsStore.formatLatency(stats.rttMs) : "—",
                     customIcon: .speed)
            qualityStatView
        }
        HStack(spacing: 12) {
            //: the LIVE traffic-spreading
            // count — Soar-verified + not-suspended paths,
            // uncapped. "—" while disconnected. The old
            // "below 16 → re-run Scan" signal is gone: dead
            // resolvers are replaced automatically.
            StatCard(title: loc.tr("home.healthy_resolvers"),
                     value: vpn.isConnected ? "\(stats.healthyResolverCount)" : "—",
                     customIcon: .dns)
            scanResolversCard
        }
        HStack(spacing: 12) {
            StatCard(title: loc.tr("home.data_today"),
                     value: StatsStore.formatBytes(stats.todayBytes),
                     customIcon: .dataUsage)
            StatCard(title: loc.tr("home.data_total"),
                     value: StatsStore.formatBytes(stats.upBytes + stats.downBytes),
                     customIcon: .storage)
        }
        HStack(spacing: 12) {
            // Connection time, matching Android (which shows it
            // instead of a monthly total on Home; the monthly total
            // is still in History). Ticks every second via the
            // 1s stats polling re-render while connected.
            StatCard(title: loc.tr("home.connection_time"),
                     value: connectionTimeValue,
                     customIcon: .timer)
            StatCard(title: loc.tr("home.streams"),
                     value: stats.maxStreams > 0
                         ? "\(stats.activeStreams)/\(stats.maxStreams)"
                         : "\(stats.activeStreams)",
                     customIcon: .swapHoriz)
        }
    }
}

/// Connection quality card: same card shell as StatCard, but the
/// value is the quality WORD (large, bold, orange) + the score
/// ("92 / 100"). No progress bar — the word + score are the whole
/// content. Compact inside (10pt vertical padding, 10pt gap) to fit
/// the shared 78pt height. Disconnected (or no live verified path
/// yet): "—".
var qualityStatView: some View {
    VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .center, spacing: 6) {
            Image("ShieldCheck")
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
            Text(loc.tr("home.connection_quality"))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        if vpn.isConnected, let score = stats.qualityScore {
            // Five-segment quality bar (design 3): lit segments =
            // quality level (5 Excellent, 4 Good, 3 Fair, 2/1 Poor).
            // No word, no number — the bar alone shows the quality.
            HStack(spacing: 4) {
                let lit = qualityBars(for: score)
                ForEach(0..<5) { i in
                    RoundedRectangle(cornerRadius: 8)
                        .fill(i < lit ? Palette.shared.accent : Color("Outline"))
                        .frame(maxWidth: .infinity)
                        .frame(height: 16)
                }
            }
        } else {
            Text("—")
                .font(.headline)
        }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: statCardHeight)
    .background(Color("Surface"))
    .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
    .hcOutline(cornerRadius: UnbarRadius.outer)
    // VoiceOver: "Connection quality, Good, 4 of 5 bars" (the bars
    // alone say nothing to a screen reader).
    .accessibilityElement(children: .ignore)
    .accessibility(label: Text(loc.tr("home.connection_quality")))
    .accessibility(value: Text(qualitySpoken))
}

/// The quality bars in words, for VoiceOver (Android a11y_quality_*).
var qualitySpoken: String {
    guard vpn.isConnected, let score = stats.qualityScore else {
        return loc.tr("a11y.no_value")
    }
    let lit = qualityBars(for: score)
    let word: String
    switch lit {
    case 5: word = loc.tr("a11y.quality_excellent")
    case 4: word = loc.tr("a11y.quality_good")
    case 3: word = loc.tr("a11y.quality_fair")
    default: word = loc.tr("a11y.quality_poor")
    }
    return loc.tr("a11y.quality_value", word, lit)
}

func qualityBars(for score: Int) -> Int {
    switch score {
    case 80...: return 5
    case 60...: return 4
    case 40...: return 3
    case 20...: return 2
    default: return 1
    }
}

/// Scan-stage state for the Home card stepper, mirroring the
/// Settings stepper: stage 1 is DONE as soon as tested
/// reaches total, stage 2 is ACTIVE while stage 1 is done and
/// the scan still runs, stages 2 and 3 are DONE once the scan
/// completes. All PENDING before any scan.
enum ScanStepState {
    case pending, active, done
}

/// Scan-resolvers shortcut card: same card
/// shell as StatCard. Top: magnifier icon + label + a small
/// orange "Scan" pill at the right (disabled/greyed while a
/// scan runs). Below: the horizontal 3-stage stepper (variant
/// C) — blue hollow circle = pending, orange spinning ring =
/// active, orange filled circle with a white check = done
/// (checks always sit inside the circle). NO text under the
/// bar — just the button and the stepper. Tapping Scan runs
/// the same testResolvers call the Settings button uses.
/// Compact inside to fit the shared 78pt height.
var scanResolversCard: some View {
    let running = vpn.testScanRunning
    return VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .center, spacing: 6) {
            Image("MagnifierCheck")
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
            // The card reads
            // "Resolvers"; its Scan pill is the action.
            Text(loc.tr("home.resolvers_label"))
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
            Button(action: { vpn.testResolvers() }) {
                Text(loc.tr("home.test_button"))
                    .font(.system(size: 11, weight: .bold))
                    .multilineTextAlignment(.center)
                    .foregroundColor(running ? .secondary : palette.onAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(running ? Color("SurfaceVariant") : palette.accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(ScaleOnPressStyle())
            .disabled(running)
        }
        HStack(alignment: .center, spacing: 0) {
            scanStepNode(scanStage1State)
            scanStepConnector
            scanStepNode(scanStage2State)
            scanStepConnector
            scanStepNode(scanStage3State)
        }
        // VoiceOver: the stepper as one "Scan progress" element whose
        // value names the current step.
        .accessibilityElement(children: .ignore)
        .accessibility(label: Text(loc.tr("a11y.scan_progress")))
        .accessibility(value: Text(scanStepSpoken))
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: statCardHeight)
    .background(Color("Surface"))
    .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
    .hcOutline(cornerRadius: UnbarRadius.outer)
}

/// True once a scan has completed (or the tunnel already has
/// verified paths) — the stepper then shows all 3 stages done.
var scanCompleted: Bool {
    !vpn.testScanRunning && (vpn.scanTestedCount > 0
        || vpn.scanRespondingCount > 0
        || vpn.scanVerifiedCount > 0
        || stats.verifiedCount > 0)
}

var scanStage1Done: Bool {
    scanCompleted || (vpn.scanTotalCount > 0 && vpn.scanTestedCount >= vpn.scanTotalCount)
}

var scanStage1State: ScanStepState {
    if scanStage1Done { return .done }
    if vpn.testScanRunning { return .active }
    return .pending
}

var scanStage2State: ScanStepState {
    if scanCompleted { return .done }
    if scanStage1Done && vpn.testScanRunning { return .active }
    return .pending
}

var scanStage3State: ScanStepState {
    scanCompleted ? .done : .pending
}

/// The current scan step in words (Android a11y_scan_*).
var scanStepSpoken: String {
    if scanStage3State == .done { return loc.tr("a11y.scan_done") }
    if scanStage2State == .active { return loc.tr("a11y.scan_verifying") }
    if scanStage1State == .active { return loc.tr("a11y.scan_testing") }
    if scanStage1State == .done { return loc.tr("a11y.scan_verifying") }
    return loc.tr("a11y.scan_idle")
}

var scanStepConnector: some View {
    Rectangle()
        .fill(Color("Outline"))
        .frame(maxWidth: .infinity)
        .frame(height: 2)
}

func scanStepNode(_ state: ScanStepState) -> some View {
    ZStack {
        switch state {
        case .done:
            ZStack {
                Circle()
                    .fill(Palette.shared.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(palette.onAccent)
            }
        case .active:
            // Orange spinning ring (the 20pt medium indicator,
            // scaled to the 18pt node).
            ActivityIndicator(color: Palette.shared.uiAccent)
                .scaleEffect(0.9)
        case .pending:
            Circle()
                .strokeBorder(Palette.shared.main, lineWidth: 2)
        }
    }
    .frame(width: 18, height: 18)
}

/// Connection time (HH:MM:SS) since the current session started,
/// matching Android's ConnectionTimeStatCard. "—" when disconnected.
var connectionTimeValue: String {
    guard vpn.isConnected,
          let start = ConnectionHistoryStore.shared.currentSessionStartedAt else {
        return "—"
    }
    return formatElapsed(Date().timeIntervalSince(start))
}

func formatElapsed(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return String(format: "%02d:%02d:%02d", h, m, s)
}

// MARK: - Server row

/// Only with no server: a
/// secondary-container card, the "No server configured" line and an
/// outlined "+ Add server" button that opens Servers. 24pt outer
/// radius, 14pt padding.
var noServerCard: some View {
    HStack(alignment: .center, spacing: 8) {
        Text(loc.tr("home.no_server_configured"))
            .font(.footnote)
            .foregroundColor(Color("Ink"))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        Button(action: { router.selectedTab = 1 }) {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 16, height: 16, alignment: .center)
                Text(loc.tr("home.add_server_cta"))
                    .font(.system(size: 14, weight: .medium))
            }
            .foregroundColor(palette.accent)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .overlay(Capsule().stroke(palette.accent, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(ScaleOnPressStyle())
    }
    .padding(14)
    .background(Color("SecondaryContainer"))
    .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
}

func toggleConnection() {
    // Connected or still connecting:
    // the footer stops it. A pending mode-switch reconnect stands down.
    vpn.cancelModeSwitch()
    if vpn.isConnected || vpn.isTransitioning {
        vpn.disconnect()
        return
    }
    vpn.connect { errorKey in
        if let key = errorKey {
            self.errorKey = key
            self.showError = true
        }
    }
}

}
