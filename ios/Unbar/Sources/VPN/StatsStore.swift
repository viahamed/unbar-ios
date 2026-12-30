// StatsStore.swift — live stats for the Model B dashboard.
//
// The extension writes a StatsSnapshot into the shared App Group about
// once a second. This store polls it on a 1-second timer while the VPN
// is up and derives current up/down speeds from deltas of the
// cumulative counters. Daily and monthly usage totals are accumulated
// locally in the shared defaults (keyed by day/month) so they survive
// app restarts.

import Foundation
import Combine
import UIKit

final class StatsStore: ObservableObject {
    static let shared = StatsStore()

    @Published var upBytes: Int64 = 0
    @Published var downBytes: Int64 = 0
    @Published var upSpeedBps: Int64 = 0
    @Published var downSpeedBps: Int64 = 0
    @Published var rttMs: Int64 = 0
    @Published var serverIP: String = ""
    @Published var serverCountry: String = ""
    @Published var tunnelState: String = "stopped"
    /// Server liveness from the extension's snapshot
    /// (Go core Stats "serverSilentMs"/"serverEverAuth") — the
    /// same fields Android parses in CoreTunnelBridge.
    @Published var serverSilentMs: Int64 = 0
    @Published var serverEverAuth: Bool = false
    /// The DISPLAY state — the single source the home
    /// pill, the Live Activity and the widget all read. Computed by
    /// DisplayStatusTracker from the VPN state + the liveness above
    /// + the kill-switch hold + the connection mode. Recomputed on
    /// every stats poll (1s tick) and on every VPN state change.
    @Published private(set) var displayStatus: DisplayStatus = .disconnected
    @Published var todayBytes: Int64 = 0
    @Published var monthBytes: Int64 = 0
    /// Soar-verified healthy resolver count (never plain-DNS alone).
    @Published var healthyResolverCount: Int = 0
    /// Background healthy probe count: size of the Go core's
    /// background probe list (the pool, minus any resolver
    /// evicted after 3 missed probes in a row).
    @Published var healthyProbeCount: Int = 0
    @Published var totalResolvers: Int = 0
    /// Stage-1 plain-DNS responding count (weak signal).
    @Published var respondingResolvers: Int = 0
    /// Probes completed in the current/most recent full scan
    /// (0 before any scan). Live "tested X" for the scan stepper.
    @Published var testedResolvers: Int = 0
    /// Soar-verified resolver paths, ranked by RTT, uncapped
    /// — every verified resolver lands in the
    /// pool.
    @Published var verifiedResolvers: [VerifiedResolver] = []
    @Published var verifiedCount: Int = 0
    @Published var scanRunning: Bool = false
    /// Live resolver paths (verified + loss + RTT) from the Go
    /// core's Stats "pathStats" — feeds the Home quality score.
    @Published var pathStats: [SoarPathStat] = []
    /// Connection quality 0-100 (Home quality card): smoothed
    /// aggregate across live paths — see rawQualityScore.
    /// nil when disconnected/nothing verified yet.
    @Published var qualityScore: Int? = nil
    /// Live tunnel stream count and its cap (256).
    @Published var activeStreams: Int = 0
    @Published var maxStreams: Int = 0
    /// "204" = rttMs is the live generate_204 ping, "dial" = the core's
    /// connect-time round trip (no live ping yet).
    @Published var rttProbe: String = ""
    /// (Android failover_switched) The server failover just switched
    /// to, for about 10 s after the switch; nil otherwise.
    @Published var failoverSwitchedTo: String? = nil
    /// Psiphon inside the tunnel (1.1.0), from the snapshot's
    /// psiphon* fields. The Settings status line and the Home row
    /// read these; exit IP/country show on Home only while
    /// psiphonConnected (never a stale exit while it reconnects).
    @Published var psiphonEnabled: Bool = false
    @Published var psiphonConnected: Bool = false
    @Published var psiphonRunning: Bool = false
    @Published var psiphonLastErr: String = ""
    @Published var psiphonRegion: String = ""
    @Published var psiphonExitIP: String = ""
    @Published var psiphonExitCountry: String = ""
    /// How long the current Psiphon pending stretch has run and how
    /// many attempts it has burned (Android psiphonPendingMs /
    /// psiphonPendingAttempts): drives connecting -> retrying ->
    /// failed on the status line. Reset when Psiphon connects, is
    /// switched off, or the tunnel drops.
    @Published var psiphonPendingMs: Int64 = 0
    @Published var psiphonPendingAttempts: Int = 0
    private var psiphonPendingSince: Date?
    private var psiphonAttemptsAtPendingStart: Int = 0
    /// Dead-region fallback (Android): the chosen country missing
    /// from a fresh reported list for 20 s means it has no usable
    /// server; fall back to Auto, saved and applied live.
    private var psiphonDeadCandidate: String = ""
    private var psiphonDeadSince: Date?
    /// Set by Home while it is on screen: the extension re-pings the
    /// live latency only then (Android homeVisible).
    var homeVisible = false
    private var lastLatencySaveAt = Date.distantPast
    private var lastLatencySaveIP = ""

    private var timer: Timer?
    private var previousUp: Int64?
    private var previousDown: Int64?
    private var previousDate: Date?
    /// EMA state for the quality score (alpha 0.3) — loss is a
    /// 20-outcome window, so the raw score jumps each poll.
    private var smoothedQualityScore: Double? = nil
    /// The display-state machine + the VPN-state
    /// subscription that recomputes it between polls (connecting/
    /// disconnecting have no stats ticks — the poll only runs while
    /// the tunnel is up).
    private let displayStatusTracker = DisplayStatusTracker()
    private var bag = Set<AnyCancellable>()

    private init() {
        VPNManager.shared.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recomputeDisplayStatus(isStatsTick: false) }
            .store(in: &bag)
    }

    /// Recomputes the display state from the current VPN
    /// state + liveness + hold + mode and publishes it on change.
    private func recomputeDisplayStatus(isStatsTick: Bool) {
        let state = VPNManager.shared.state
        let blocked = state == .connected && tunnelState == "blocked"
        let next = displayStatusTracker.update(
            vpnState: state,
            blocked: blocked,
            serverSilentMs: serverSilentMs,
            serverEverAuth: serverEverAuth,
            mode: AppSettings.shared.connectionMode,
            isStatsTick: isStatsTick)
        if next != displayStatus { displayStatus = next }
    }

    func startPolling() {
        stopPolling()
        previousUp = nil
        previousDown = nil
        previousDate = nil
        loadUsageTotals()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.poll()
        }
        poll()
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
        // No live snapshot any more: the display state
        // goes back to Disconnected and the liveness resets, so a
        // later session never inherits the previous one's values —
        // including a stale "blocked" (a reconnect would otherwise
        // flash "Reconnecting…" until the first poll lands).
        tunnelState = "stopped"
        serverSilentMs = 0
        serverEverAuth = false
        if displayStatus != .disconnected { displayStatus = .disconnected }
    }

    private func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "usage-day-" + formatter.string(from: date)
    }

    private func monthKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return "usage-month-" + formatter.string(from: date)
    }

    private func loadUsageTotals() {
        let defaults = AppGroup.defaults
        let now = Date()
        todayBytes = defaults?.object(forKey: dayKey(now)) as? Int64 ?? 0
        monthBytes = defaults?.object(forKey: monthKey(now)) as? Int64 ?? 0
    }

    private func poll() {
        guard let defaults = AppGroup.defaults,
              let data = defaults.data(forKey: SharedKey.stats),
              let snapshot = StatsSnapshot.decode(data) else {
            return
        }
        let now = Date()
        if let prevUp = previousUp, let prevDown = previousDown,
           let prevDate = previousDate {
            let elapsed = now.timeIntervalSince(prevDate)
            if elapsed > 0 {
                upSpeedBps = Int64(Double(snapshot.up - prevUp) / elapsed)
                downSpeedBps = Int64(Double(snapshot.down - prevDown) / elapsed)
                let delta = max(Int64(0), (snapshot.up - prevUp) + (snapshot.down - prevDown))
                if delta > 0 {
                    todayBytes += delta
                    monthBytes += delta
                    defaults.set(todayBytes, forKey: dayKey(now))
                    defaults.set(monthBytes, forKey: monthKey(now))
                }
            }
        }
        previousUp = snapshot.up
        previousDown = snapshot.down
        previousDate = now
        upBytes = snapshot.up
        downBytes = snapshot.down
        rttMs = snapshot.rttMs
        rttProbe = snapshot.rttProbe
        if homeVisible && UIApplication.shared.applicationState == .active {
            defaults.set(now.timeIntervalSince1970, forKey: SharedFlags.homeVisibleAt)
        }
        let noticeAt = defaults.double(forKey: SharedFlags.failoverNoticeAt)
        let notice = now.timeIntervalSince1970 - noticeAt < 10
            ? defaults.string(forKey: SharedFlags.failoverNoticeName) : nil
        if notice != failoverSwitchedTo { failoverSwitchedTo = notice }
        saveLiveLatency(snapshot, now: now)
        serverIP = snapshot.serverIP
        serverCountry = snapshot.serverCountry
        tunnelState = snapshot.state
        serverSilentMs = snapshot.serverSilentMs
        serverEverAuth = snapshot.serverEverAuth
        healthyResolverCount = snapshot.healthyResolvers
        healthyProbeCount = snapshot.healthyProbeCount
        totalResolvers = snapshot.totalResolvers
        respondingResolvers = snapshot.respondingResolvers
        testedResolvers = snapshot.testedResolvers
        verifiedResolvers = snapshot.verifiedResolvers
        verifiedCount = snapshot.verifiedCount
        scanRunning = snapshot.scanRunning
        pathStats = snapshot.pathStats
        // Home quality score: smoothed aggregate (see
        // rawQualityScore). EMA (alpha 0.3) keeps the bars from
        // flickering — loss is a 20-outcome window, so the raw
        // score jumps each poll.
        if let raw = rawQualityScore(from: snapshot.pathStats) {
            if let prev = smoothedQualityScore {
                smoothedQualityScore = prev * 0.7 + Double(raw) * 0.3
            } else {
                smoothedQualityScore = Double(raw)
            }
            qualityScore = Int(smoothedQualityScore!.rounded())
        } else {
            smoothedQualityScore = nil
            qualityScore = nil
        }
        activeStreams = snapshot.activeStreams
        maxStreams = snapshot.maxStreams
        updatePsiphon(snapshot, now: now)
        // One stats tick: the display state follows the
        // fresh liveness, with the hysteresis exit counting here.
        recomputeDisplayStatus(isStatsTick: true)
    }

    /// One stats tick of Psiphon state: publish the core's fields,
    /// track the pending stretch, store a reported region list and
    /// run the dead-region fallback (Android TunnelManager).
    private func updatePsiphon(_ snapshot: StatsSnapshot, now: Date) {
        psiphonEnabled = snapshot.psiphonEnabled
        psiphonConnected = snapshot.psiphonConnected
        psiphonRunning = snapshot.psiphonRunning
        psiphonLastErr = snapshot.psiphonLastErr
        psiphonRegion = snapshot.psiphonRegion
        psiphonExitIP = snapshot.psiphonExitIP
        psiphonExitCountry = snapshot.psiphonExitCountry
        let tunnelConnected = snapshot.state == "connected"
        if tunnelConnected && snapshot.psiphonEnabled && !snapshot.psiphonConnected {
            if psiphonPendingSince == nil {
                psiphonPendingSince = now
                psiphonAttemptsAtPendingStart = snapshot.psiphonAttempts
            }
            psiphonPendingMs = Int64(now.timeIntervalSince(psiphonPendingSince ?? now) * 1000)
            psiphonPendingAttempts = max(0, snapshot.psiphonAttempts - psiphonAttemptsAtPendingStart)
        } else {
            psiphonPendingSince = nil
            psiphonPendingMs = 0
            psiphonPendingAttempts = 0
        }
        // Only a completed report moves the stored list:
        // reported-empty clears it (every known region is dead),
        // not-yet-reported keeps it.
        let settings = AppSettings.shared
        if snapshot.psiphonRegionsReported,
           snapshot.psiphonRegions != settings.psiphonKnownRegions {
            settings.psiphonKnownRegions = snapshot.psiphonRegions
        }
        // Dead selected region: a fresh report without the chosen
        // country, still missing after 20 s, falls back to Auto —
        // only while Psiphon is on and not connected through it, and
        // only if the stored choice is still that country, so a
        // newer tap is never overwritten.
        let regionMissing = !snapshot.psiphonRegion.isEmpty && snapshot.psiphonEnabled
            && !snapshot.psiphonConnected && snapshot.psiphonRegionsReported
            && !snapshot.psiphonRegions.contains(snapshot.psiphonRegion)
        if !regionMissing {
            psiphonDeadCandidate = ""
            psiphonDeadSince = nil
        } else if psiphonDeadCandidate != snapshot.psiphonRegion {
            psiphonDeadCandidate = snapshot.psiphonRegion
            psiphonDeadSince = now
        } else if let since = psiphonDeadSince,
                  now.timeIntervalSince(since) >= 20,
                  settings.psiphonEnabled,
                  validPsiphonRegion(settings.psiphonRegion) == snapshot.psiphonRegion {
            psiphonDeadCandidate = ""
            psiphonDeadSince = nil
            settings.psiphonRegion = ""
            VPNManager.shared.sendNetTestMessage(PsiphonMessage.apply) { _ in }
        }
    }

    /// (Android TunnelManager, H9) Every 5 minutes while
    /// connected (and when the server IP changes), the session server's
    /// latency is saved on it: the live ping labelled "204", or the
    /// connect-time value labelled "dial" until a live ping exists —
    /// so the Servers card never shows a stale number as fresh.
    private func saveLiveLatency(_ snapshot: StatsSnapshot, now: Date) {
        guard snapshot.state == "connected", !snapshot.serverIP.isEmpty,
              snapshot.rttMs > 0, !snapshot.sessionZone.isEmpty else { return }
        guard snapshot.serverIP != lastLatencySaveIP
                || now.timeIntervalSince(lastLatencySaveAt) >= 300 else { return }
        lastLatencySaveIP = snapshot.serverIP
        lastLatencySaveAt = now
        let settings = AppSettings.shared
        guard var server = settings.servers.first(where: {
            $0.zone.trimmingCharacters(in: .whitespaces) == snapshot.sessionZone
        }) else { return }
        server.lastLatencyMs = Int(snapshot.rttMs)
        server.lastLatencyProbe = snapshot.rttProbe == Server.probePing ? Server.probePing : Server.probeDial
        server.lastTestError = ""
        server.lastTestedAtMs = Int64(now.timeIntervalSince1970 * 1000)
        // Last-known server IP, like Android's stats
        // loop persist: the guard above already requires a non-empty
        // live IP, so this never blanks a saved value.
        server.lastServerIp = snapshot.serverIP
        settings.updateServer(server)
    }


    // MARK: - Formatting
    /// Connection quality (Home quality card): 0-100 aggregated
    /// across ALL live verified paths — not just the best one, so
    /// one lucky path can't mask a dying tunnel and one hiccup on
    /// the best path can't tank the score. Loss = mean across live
    /// paths; RTT = median (robust to one very slow/fast path).
    /// Redundancy penalizes the FRACTION of configured paths that
    /// are dead — a deliberately single-path setup (1/1 live) is
    /// not fragile, but 1 live out of 16 configured is.
    /// RTT penalty starts at 80 ms and ramps (rtt-80)/10, capped
    /// at 40 — RTT is what the user feels on every query. nil when
    /// no live verified path exists (disconnected/nothing
    /// verified yet).
    private func rawQualityScore(from paths: [SoarPathStat]) -> Int? {
        let live = paths.filter { $0.verified && !$0.suspended }
        guard !live.isEmpty else { return nil }
        let meanLoss = live.reduce(0.0) { $0 + $1.loss } / Double(live.count)
        let sortedRtt = live.map { $0.rttMs }.sorted()
        let medianRtt = sortedRtt[live.count / 2]
        let rttPenalty = min(40.0, max(0.0, Double(medianRtt - 80) / 10.0))
        let redundancyPenalty = (1.0 - Double(live.count) / Double(paths.count)) * 20.0
        let score = 100.0 - meanLoss * 60.0 - rttPenalty - redundancyPenalty
        return Int(max(0.0, min(100.0, score)).rounded())
    }

    // LRM prefix: amounts are mathematical (left-to-right), so they must render
    // as "1.1 MB" even in the Persian RTL locale (which would flip it to "MB 1.1").
    static func formatBytes(_ bytes: Int64) -> String {
        let lrm = "\u{200E}"
        let value = Double(bytes)
        switch value {
        case 0..<1024:
            return lrm + "\(bytes) B"
        case 1024..<(1024 * 1024):
            return lrm + String(format: "%.1f KB", value / 1024)
        case (1024 * 1024)..<(1024 * 1024 * 1024):
            return lrm + String(format: "%.1f MB", value / (1024 * 1024))
        default:
            return lrm + String(format: "%.2f GB", value / (1024 * 1024 * 1024))
        }
    }

    static func formatSpeed(_ bytesPerSecond: Int64) -> String {
        return formatBytes(bytesPerSecond) + "/s"
    }

    static func formatLatency(_ ms: Int64) -> String {
        // LRM prefix (same reason as formatBytes): "3048 ms" must not flip to "ms 3048" in RTL.
        return "\u{200E}\(ms) ms"
    }
}
