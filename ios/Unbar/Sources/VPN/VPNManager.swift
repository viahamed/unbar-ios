// VPNManager.swift — owns the system VPN configuration
// (NETunnelProviderManager) and talks to the UnbarTunnel extension.
//
// The app itself never runs the tunnel. It configures the system VPN,
// starts/stops it, and reads live stats the extension writes into the
// shared App Group. The one exception is server testing: the app links
// the Core framework too, so "Test" and "auto-select fastest" run a
// throwaway Core tunnel in the app process (no TUN involved — Start
// plus Test, then Stop).
//
// Protection "Always-on" is on-demand VPN
// (NEOnDemandRuleConnect): with it on, the system brings the tunnel up
// whenever network is available. "Kill switch" sets includeAllNetworks
// (VPN mode) and tells the extension to keep the tunnel up and block
// traffic while it reconnects, instead of letting traffic go direct.
// A user Disconnect turns on-demand off first (or iOS would reconnect
// at once); the next Connect turns it back on per the setting.

import Foundation
import NetworkExtension
import Combine
import UnbarCore

enum VPNState: Equatable {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case reasserting
    case invalid

    static func from(_ status: NEVPNStatus) -> VPNState {
        switch status {
        case .connected: return .connected
        case .connecting: return .connecting
        case .disconnected: return .disconnected
        case .disconnecting: return .disconnecting
        case .reasserting: return .reasserting
        case .invalid: return .invalid
        @unknown default: return .invalid
        }
    }
}

final class VPNManager: ObservableObject {
    static let shared = VPNManager()

    static let providerBundleId = "org.breakthebarriers.unbar.UnbarTunnel"

    @Published private(set) var state: VPNState = .disconnected
    @Published private(set) var lastError: String?

    /// Resolver-scan state (the "Test resolvers" full scan): true
    /// from the moment the scan starts until the core reports it
    /// finished (or the 240s cap hits, so it never sticks).
    @Published private(set) var testScanRunning: Bool = false
    /// True while a running full scan is paused (Pause button).
    /// Reset at scan start; the stepper's Pause/Resume button
    /// flips from this flag.
    @Published private(set) var scanPaused: Bool = false
    /// True while a silent background re-scan runs (,
    /// item 40). Separate from testScanRunning, which a silent
    /// scan never publishes — but a manual scan must still wait
    /// for it, and vice versa, so two scans never fight over
    /// scanTunnel.
    private var backgroundScanRunning: Bool = false
    /// The throwaway tunnel the running scan uses, so Stop/
    /// Pause/Resume can reach the Go core mid-scan. Nil when
    /// no scan is running. Guarded by scanTunnelLock: the scan
    /// loop sets/clears it on scanQueue while the controls read
    /// it from scanControlQueue.
    private var scanTunnel: CoreTunnel?
    private let scanTunnelLock = NSLock()
    private func setScanTunnel(_ tunnel: CoreTunnel?) {
        scanTunnelLock.lock(); defer { scanTunnelLock.unlock() }
        scanTunnel = tunnel
    }
    private func currentScanTunnel() -> CoreTunnel? {
        scanTunnelLock.lock(); defer { scanTunnelLock.unlock() }
        return scanTunnel
    }
    /// Stage-1 plain-DNS responding count from the last scan.
    @Published private(set) var scanRespondingCount: Int = 0
    /// Soar-verified resolvers from the last scan (empty while
    /// disconnected, by design — with no tunnel client there is
    /// nothing to verify against).
    @Published private(set) var scanVerifiedResolvers: [VerifiedResolver] = []
    /// Soar-verified count from the last scan.
    @Published private(set) var scanVerifiedCount: Int = 0
    /// addresses the core left out of the scanned resolver
    /// list (ranges larger than /20 skipped, or the 5000 cap) —
    /// Stats "resolverListDropped". 0 = nothing left out.
    @Published private(set) var scanListDropped: Int = 0
    /// Live stage-1 progress of the running scan: probes completed
    /// (from the throwaway tunnel's Stats "testedResolvers") and
    /// the scan's total probe count. Reset at scan start.
    @Published private(set) var scanTestedCount: Int = 0
    @Published private(set) var scanTotalCount: Int = 0

    // The saved-configuration manager, read/written from the main
    // queue (status, disconnect) and workQueue (connect, settings).
    private var _manager: NETunnelProviderManager?
    private let managerLock = NSLock()
    private var manager: NETunnelProviderManager? {
        get { managerLock.lock(); defer { managerLock.unlock() }; return _manager }
        set { managerLock.lock(); defer { managerLock.unlock() }; _manager = newValue }
    }
    /// Bumped by every user connect/disconnect intent. A config save
    /// that finishes after a newer intent (above all a disconnect)
    /// must not start the tunnel or re-arm on-demand: saves are
    /// serialised on workQueue (see saveManager) and each step
    /// re-checks its generation.
    private var configGeneration = 0
    private let configGenerationLock = NSLock()
    private func nextConfigGeneration() -> Int {
        configGenerationLock.lock(); defer { configGenerationLock.unlock() }
        configGeneration += 1
        return configGeneration
    }
    private func isCurrentGeneration(_ generation: Int) -> Bool {
        configGenerationLock.lock(); defer { configGenerationLock.unlock() }
        return generation == configGeneration
    }
    private var statusObserver: NSObjectProtocol?
    private let workQueue = DispatchQueue(label: "org.breakthebarriers.unbar.vpnmanager",
                                          qos: .userInitiated)
    /// A scan can run up to 240s; it gets its own queue so it never
    /// blocks server tests on workQueue.
    private let scanQueue = DispatchQueue(label: "org.breakthebarriers.unbar.resolverscan",
                                          qos: .utility)
    /// Stop/Pause/Resume run here, never on scanQueue: the scan
    /// itself occupies scanQueue for up to 240s, so a control queued
    /// there would only run after the scan it was meant to stop.
    private let scanControlQueue = DispatchQueue(label: "org.breakthebarriers.unbar.resolverscan.control",
                                                 qos: .userInitiated)
    /// Guards stale async test results (a new test invalidates old ones).
    private var testGeneration = 0
    /// Guards stale async scan results (a new scan invalidates old ones).
    private var scanGeneration = 0

    private init() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshStatus()
        }
        refreshManager { [weak self] in
            self?.refreshStatus()
        }
    }

    deinit {
        if let observer = statusObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }


    // MARK: - Status
    func refreshStatus() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshStatus() }
            return
        }
        if let manager = manager {
            state = VPNState.from(manager.connection.status)
        } else {
            state = .invalid
        }
        lastError = AppGroup.defaults?.string(forKey: SharedKey.lastError)
    }

    var isConnected: Bool { state == .connected }
    var isTransitioning: Bool {
        state == .connecting || state == .disconnecting || state == .reasserting
    }


    // MARK: - Manager loading
    private func refreshManager(completion: (() -> Void)? = nil) {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            if let error = error {
                SharedLog.append("Failed to load VPN managers: \(error.localizedDescription)", level: .error, tag: "VPNManager")
                DispatchQueue.main.async { completion?() }
                return
            }
            let ours = managers?.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
                    == VPNManager.providerBundleId
            })
            self?.manager = ours
            DispatchQueue.main.async { completion?() }
        }
    }


    // MARK: - Connect/disconnect
    /// Start the tunnel for the active server. `completion` reports a
    /// configuration error (e.g. no server yet); tunnel failures after
    /// start are reported through `state` and `lastError`.
    func connect(completion: @escaping (String?) -> Void) {
        let generation = nextConfigGeneration()
        let settings = AppSettings.shared
        // "Fastest" on the Servers screen: test the saved
        // servers first and make the fastest the active one. When none
        // answers, connect to the user's server as before.
        // OFF means off: stored RTTs or an unhealthy active server
        // must never override the user's selected server.
        if settings.autoSelectOnConnect && settings.servers.count > 1 {
            autoSelectFastest { [weak self] _ in
                // A disconnect during the tests cancels this connect.
                guard let self = self, self.isCurrentGeneration(generation) else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                self.connectActive(generation: generation, completion: completion)
            }
            return
        }
        connectActive(generation: generation, completion: completion)
    }

    private func connectActive(generation: Int, completion: @escaping (String?) -> Void) {
        let settings = AppSettings.shared
        guard let server = settings.activeServer else {
            completion("no_server")
            return
        }
        guard server.isValid else {
            completion("server_invalid")
            return
        }
        let config = settings.tunnelConfig(for: server)
        // A user connect starts a fresh session: an error from an
        // earlier one no longer describes it.
        AppGroup.defaults?.removeObject(forKey: SharedKey.lastError)
        let killSwitch = settings.killSwitch
        workQueue.async { [weak self] in
            guard let self = self else { return }
            self.configureAndStart(config: config, onDemand: settings.onDemandEnabled,
                                   killSwitch: killSwitch, generation: generation,
                                   completion: completion)
        }
    }

    /// Kill switch on the saved protocol. includeAllNetworks
    /// makes iOS send ALL traffic into the tunnel (no route can bypass
    /// it) and block it while the tunnel is up but not passing traffic;
    /// local networks (AirDrop, printers, the router) stay reachable.
    /// VPN mode only: SOCKS mode captures no traffic, and
    /// includeAllNetworks there would black-hole the whole device.
    private static func applyKillSwitch(_ on: Bool, mode: String, to proto: NETunnelProviderProtocol) {
        let enabled = on && mode == "vpn"
        proto.includeAllNetworks = enabled
        if #available(iOS 14.2, *) {
            proto.excludeLocalNetworks = enabled
        }
    }

    /// The provider configuration to save. The SOCKS password is
    /// synced to the shared Keychain and then omitted, so the saved
    /// configuration (which an on-demand start reads with the app not
    /// running) carries no password; the extension reads the Keychain
    /// itself. Only when that Keychain write fails — or in VPN mode,
    /// where no SOCKS listener runs at all — is the behaviour
    /// different: VPN mode omits username and password outright, and
    /// a failed write falls back to carrying the password in the
    /// configuration rather than silently breaking SOCKS auth.
    private static func providerConfiguration(for config: TunnelConfig) -> [String: Any] {
        guard config.mode == "socks" else {
            var dict = config.asDictionary(includeSocksPassword: false)
            dict.removeValue(forKey: "socksUsername")
            return dict
        }
        if SocksKeychain.setPassword(config.socksPassword) {
            return config.asDictionary(includeSocksPassword: false)
        }
        SharedLog.append("Shared Keychain unavailable; SOCKS password kept in the saved configuration",
                         level: .warn, tag: "VPNManager")
        return config.asDictionary(includeSocksPassword: true)
    }

    /// Save and wait for it. Call only on workQueue: serialising the
    /// actual saves (not just their initiation) is what stops a slow
    /// connect save landing after a disconnect save and re-arming
    /// on-demand. The completion runs on the main queue; the wait is
    /// bounded so a lost completion can never wedge workQueue.
    private func saveManager(_ manager: NETunnelProviderManager) -> Error? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Error?
        manager.saveToPreferences { error in
            result = error
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 15) == .timedOut {
            SharedLog.append("Save timed out", level: .warn, tag: "VPNManager")
            return nil
        }
        return result
    }

    /// Reload after a save and wait, on workQueue like saveManager.
    private func reloadManager(_ manager: NETunnelProviderManager) -> Error? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Error?
        manager.loadFromPreferences { error in
            result = error
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 15) == .timedOut {
            SharedLog.append("Reload after save timed out", level: .warn, tag: "VPNManager")
            return nil
        }
        return result
    }

    // Runs on workQueue.
    private func configureAndStart(config: TunnelConfig, onDemand: Bool, killSwitch: Bool,
                                   generation: Int,
                                   completion: @escaping (String?) -> Void) {
        guard isCurrentGeneration(generation) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = VPNManager.providerBundleId
        proto.serverAddress = config.zone
        proto.providerConfiguration = Self.providerConfiguration(for: config)
        // The extension disconnects on its own when the tunnel fails
        // (kill switch off); keep the session alive across short
        // network changes.
        proto.disconnectOnSleep = false
        Self.applyKillSwitch(killSwitch, mode: config.mode, to: proto)

        let manager = self.manager ?? NETunnelProviderManager()
        manager.localizedDescription = "Unbar"
        manager.protocolConfiguration = proto
        manager.isEnabled = true
        manager.isOnDemandEnabled = onDemand
        // Always-on (iOS on-demand): bring the tunnel up whenever
        // network is available.
        manager.onDemandRules = onDemand ? [NEOnDemandRuleConnect()] : []

        if let error = saveManager(manager) {
            SharedLog.append("Save failed: \(error.localizedDescription)", level: .error, tag: "VPNManager")
            DispatchQueue.main.async { completion("save_failed") }
            return
        }
        self.manager = manager
        // A disconnect while the save was in flight wins: do not
        // start, and leave on-demand as the disconnect's own save
        // (queued behind this one on workQueue) sets it.
        guard isCurrentGeneration(generation) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        if let error = reloadManager(manager) {
            SharedLog.append("Reload after save failed: \(error.localizedDescription)", level: .error, tag: "VPNManager")
            DispatchQueue.main.async { completion("save_failed") }
            return
        }
        guard isCurrentGeneration(generation) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        guard let session = manager.connection as? NETunnelProviderSession else {
            DispatchQueue.main.async { completion("session_unavailable") }
            return
        }
        do {
            try session.startVPNTunnel(options: nil)
            DispatchQueue.main.async { [weak self] in
                self?.refreshStatus()
                completion(nil)
            }
        } catch {
            SharedLog.append("startVPNTunnel failed: \(error.localizedDescription)", level: .error, tag: "VPNManager")
            DispatchQueue.main.async { completion("start_failed") }
        }
    }

    /// A user disconnect. With Always-on (on-demand) armed, stopping
    /// the tunnel alone is undone by iOS at once — the on-demand rule
    /// reconnects it. So on-demand is switched off in the saved
    /// configuration first, then the tunnel is stopped; the next
    /// connect (configureAndStart) turns it back on per the setting.
    /// A save failure still stops the tunnel. Runs on workQueue
    /// behind any in-flight connect/settings save, and bumps the
    /// config generation so that save cannot start or re-arm
    /// on-demand after this disconnect.
    func disconnect() {
        // A user disconnect is not "the VPN went off after an error".
        AppGroup.defaults?.removeObject(forKey: SharedKey.lastError)
        _ = nextConfigGeneration()
        workQueue.async { [weak self] in
            guard let self = self else { return }
            guard let manager = self.manager else {
                self.refreshStatus()
                return
            }
            if manager.isOnDemandEnabled {
                manager.isOnDemandEnabled = false
                if let error = self.saveManager(manager) {
                    SharedLog.append("Disconnect: turning Always-on off failed: \(error.localizedDescription)", level: .warn, tag: "VPNManager")
                }
            }
            // A newer connect's own save is queued behind this
            // work, so stopping here cannot kill it.
            (manager.connection as? NETunnelProviderSession)?.stopVPNTunnel()
            self.refreshStatus()
        }
    }

    /// The live tunnel state, after reloading the saved
    /// configuration (the app may just have been launched). Used to
    /// word the unbar://toggle confirmation before anything toggles.
    func currentStateForToggle(completion: @escaping (VPNState) -> Void) {
        refreshManager { [weak self] in
            guard let self = self else { completion(.invalid); return }
            self.refreshStatus()
            completion(self.state)
        }
    }

    /// The widget's/
    /// Live Activity's button, run in the app process (iOS 17
    /// LiveActivityIntent) or from an unbar://toggle link (iOS 14-16).
    /// Reads the LIVE state after reloading the saved configuration
    /// (the app may just have been launched for it): connected,
    /// connecting or disconnecting -> disconnect; otherwise connect.
    func toggleFromWidget(completion: @escaping () -> Void) {
        refreshManager { [weak self] in
            guard let self = self else { completion(); return }
            self.refreshStatus()
            switch self.state {
            case .connected, .connecting, .disconnecting, .reasserting:
                SharedLog.append("Widget: disconnect", level: .info, tag: "VPNManager")
                self.disconnect()
                completion()
            default:
                guard AppSettings.shared.activeServer != nil else {
                    completion()
                    return
                }
                SharedLog.append("Widget: connect", level: .info, tag: "VPNManager")
                self.connect { error in
                    if let error = error {
                        SharedLog.append("Widget: connect failed (\(error))", level: .warn, tag: "VPNManager")
                    }
                    completion()
                }
            }
        }
    }

    /// Guards a running mode switch: a newer switch (or a user
    /// connect/disconnect in between) makes an older one stand down.
    private var modeSwitchGeneration = 0

    /// The
    /// Home VPN/Proxy switch. The mode is stored at once. While
    /// disconnected that is all: it applies on the next connect. While
    /// connected (or connecting) the tunnel is stopped, then — once it
    /// reports disconnected (at most 15 s) and a further 6 s for the
    /// old session to wind down fully — started again in the new mode,
    /// about 10 s in all. If the stop does not complete in 15 s the
    /// mode stays switched but the tunnel stays down.
    func switchMode(_ mode: ConnectionMode) {
        let settings = AppSettings.shared
        guard mode != settings.connectionMode else { return }
        settings.connectionMode = mode
        guard state == .connected || state == .connecting || state == .reasserting else { return }
        modeSwitchGeneration += 1
        let generation = modeSwitchGeneration
        SharedLog.append("Mode switch: reconnecting in \(mode.rawValue) mode", level: .info, tag: "VPNManager")
        disconnect()
        waitForModeSwitchStop(generation: generation, deadline: Date().addingTimeInterval(15))
    }

    /// A user Connect/Disconnect on Home overrides a pending mode
    /// switch reconnect.
    func cancelModeSwitch() {
        modeSwitchGeneration += 1
    }

    private func waitForModeSwitchStop(generation: Int, deadline: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self, generation == self.modeSwitchGeneration else { return }
            if self.state == .disconnected || self.state == .invalid {
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                    guard let self = self, generation == self.modeSwitchGeneration,
                          self.state == .disconnected || self.state == .invalid else { return }
                    self.connect { error in
                        if let error = error {
                            SharedLog.append("Mode switch: reconnect failed (\(error))", level: .warn, tag: "VPNManager")
                        }
                    }
                }
                return
            }
            guard Date() < deadline else {
                SharedLog.append("Mode switch: disconnect did not complete in 15s; staying disconnected", level: .warn, tag: "VPNManager")
                return
            }
            self.waitForModeSwitchStop(generation: generation, deadline: deadline)
        }
    }

    /// Apply a settings change (e.g. on-demand toggled) without
    /// reconnecting: rewrites the saved configuration.
    /// On-demand is only armed here while a session is
    /// live (connected/connecting) or already armed: after a user
    /// disconnect it stays off, so saving Settings never reconnects
    /// a VPN the user turned off. The kill switch follows the setting;
    /// iOS may apply an includeAllNetworks change only on the next
    /// connect.
    func applySettings(completion: (() -> Void)? = nil) {
        let settings = AppSettings.shared
        guard let server = settings.activeServer else {
            completion?()
            return
        }
        let config = settings.tunnelConfig(for: server)
        // A connect/disconnect issued after this settings save
        // supersedes it: the stale save must not re-arm on-demand
        // or overwrite the newer configuration.
        configGenerationLock.lock()
        let generation = configGeneration
        configGenerationLock.unlock()
        workQueue.async { [weak self] in
            guard let self = self, self.isCurrentGeneration(generation),
                  let manager = self.manager else {
                DispatchQueue.main.async { completion?() }
                return
            }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = VPNManager.providerBundleId
            proto.serverAddress = config.zone
            proto.providerConfiguration = Self.providerConfiguration(for: config)
            proto.disconnectOnSleep = false
            Self.applyKillSwitch(settings.killSwitch, mode: config.mode, to: proto)
            manager.protocolConfiguration = proto
            let status = manager.connection.status
            let sessionLive = status != .disconnected && status != .invalid
            manager.isOnDemandEnabled = settings.onDemandEnabled
                && (sessionLive || manager.isOnDemandEnabled)
            manager.onDemandRules = settings.onDemandEnabled ? [NEOnDemandRuleConnect()] : []
            _ = self.saveManager(manager)
            DispatchQueue.main.async { completion?() }
        }
    }


    // MARK: - Server testing (Core in the app process)
    /// Tests one server with a throwaway Core tunnel: Start, Test,
    /// then (Android TunnelManager.testServer, C6) the real
    /// generate_204 latency through the tunnel (TestLatency), falling
    /// back to the dial time — labelled "dial" — when the ping fails
    /// but the dial worked. Completion gives latency in ms, an error
    /// message, and the probe ("204"/"dial"). The result is saved on
    /// the server (latency + probe, or the failure, which the card shows
    /// as Unreachable), like Android's updateServerTestResult.
    /// Runs off the main thread; Test can block for up to ~30s.
    func testServer(_ server: Server,
                           completion: @escaping (Int?, String?, String?) -> Void) {
        testGeneration += 1
        let generation = testGeneration
        workQueue.async {
            let result = Self.runServerTest(server)
            DispatchQueue.main.async {
                Self.persistTestResult(server, result)
                if generation == self.testGeneration {
                    completion(result.latency, result.error, result.probe)
                }
            }
        }
    }

    private struct ServerTestResult {
        var latency: Int?
        var error: String?
        var probe: String?
        /// Live server IP from the Go core's Stats
        /// ("serverIP"), like Android's testServer reading
        /// probeBridge.stats.serverIp. nil when Go had not resolved
        /// it yet — the stored last-known IP is then kept.
        var serverIP: String? = nil
    }

    /// One server test on the calling queue (never the main thread).
    private static func runServerTest(_ server: Server) -> ServerTestResult {
        let settings = AppSettings.shared
        guard let tunnel = CoreNewTunnel() else {
            return ServerTestResult(latency: nil, error: "core_unavailable", probe: nil)
        }
        tunnel.setMTU(settings.mtu)
        tunnel.setMaxAnswer(settings.maxAnswer)
        do {
            try tunnel.start(server.zone.trimmingCharacters(in: .whitespaces),
                             serverKeyB64: server.serverKeyB64.trimmingCharacters(in: .whitespaces),
                             resolvers: settings.connectResolvers,
                             discoveryEnabled: settings.connectDiscoveryEnabled,
                             country: "IR",
                             tcpMode: settings.tcpModeString)
        } catch {
            SharedLog.append("ServerTest: \(server.name): \(error.localizedDescription)", level: .error, tag: "ServerTest")
            return ServerTestResult(latency: nil, error: error.localizedDescription, probe: nil)
        }
        let start = Date()
        let failure = tunnel.test()
        let dialMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard failure.isEmpty else {
            try? tunnel.stop()
            SharedLog.append("ServerTest: \(server.name): \(failure)", level: .error, tag: "ServerTest")
            return ServerTestResult(latency: nil, error: failure, probe: nil)
        }
        let ping = tunnel.testLatency()
        // Live server IP while the test tunnel is
        // still up — StatsSnapshot.fromStatsJSON is already used for
        // tunnel.stats elsewhere in this file (testResolvers).
        let liveIP = StatsSnapshot.fromStatsJSON(tunnel.stats())?.serverIP
        try? tunnel.stop()
        let result = ping > 0
            ? ServerTestResult(latency: Int(ping), error: nil, probe: Server.probePing, serverIP: liveIP)
            : ServerTestResult(latency: dialMs, error: nil, probe: Server.probeDial, serverIP: liveIP)
        SharedLog.append("ServerTest: \(server.name): \(result.latency ?? 0)ms (\(result.probe ?? ""))", level: .info, tag: "ServerTest")
        return result
    }

    /// Saves a test result on the stored server (main thread) — only
    /// when the tested zone and key are the stored ones (an unsaved
    /// edit's test never lands on the saved server).
    private static func persistTestResult(_ tested: Server, _ result: ServerTestResult) {
        guard var stored = AppSettings.shared.servers.first(where: { $0.id == tested.id }),
              stored.zone == tested.zone, stored.serverKeyB64 == tested.serverKeyB64 else { return }
        stored.lastLatencyMs = result.latency
        stored.lastTestError = result.error ?? ""
        stored.lastLatencyProbe = result.probe
        stored.lastTestedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        // Only a real IP overwrites the last-known
        // one: on failure (nil) or before Go resolved it (""), the
        // stored value survives — like Android's failure branch,
        // which keeps server.lastServerIp. (Android's success branch
        // writes stats.serverIp even when blank; the guard here is
        // deliberate — a blank write would defeat the last-known IP.)
        if let ip = result.serverIP, !ip.isEmpty {
            stored.lastServerIp = ip
        }
        AppSettings.shared.updateServer(stored)
    }

    /// Tests every server and picks the fastest that works. The winner
    /// becomes the active server. Each result is saved on its server,
    /// like Android's auto-select (every test is persisted).
    func autoSelectFastest(completion: @escaping (Server?) -> Void) {
        let servers = AppSettings.shared.servers
        guard !servers.isEmpty else {
            completion(nil)
            return
        }
        // Runs on a global queue, NOT on workQueue: each test dispatches
        // onto workQueue and this loop waits on a semaphore for it, so
        // waiting here must never block workQueue itself.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var best: (server: Server, latency: Int)?
            // Test sequentially: parallel tunnels fight over resolvers.
            for server in servers {
                if !AppSettings.shared.autoSelectOnConnect {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                var result = ServerTestResult()
                self.workQueue.sync {
                    result = Self.runServerTest(server)
                }
                DispatchQueue.main.async { Self.persistTestResult(server, result) }
                if let latency = result.latency {
                    if best == nil || latency < best!.latency {
                        best = (server, latency)
                    }
                }
            }
            if let winner = best, AppSettings.shared.autoSelectOnConnect {
                DispatchQueue.main.async {
                    // Turning Fastest off during tests cancels selection.
                    guard AppSettings.shared.autoSelectOnConnect else {
                        completion(nil)
                        return
                    }
                    AppSettings.shared.selectServer(winner.server)
                    completion(winner.server)
                }
            } else {
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }


    // MARK: - Resolver scan (two-stage, the ONLY full scan)
    /// Runs a one-off full resolver scan — the ONLY full scan;
    /// connects never trigger one. Non-blocking: the core runs it in
    /// a goroutine and Stats reports scanRunning while it runs.
    /// Safe to call while disconnected: the probe list is set from
    /// the current settings first (a fresh tunnel object has an empty
    /// probe list — only Start sets it — so without this the scan
    /// would be a no-op when disconnected). Custom mode scans only
    /// the user's resolvers; Built-in mode passes an empty list with
    /// discovery on and the core uses the bundled list.
    ///
    /// Stage 1 is the plain-DNS probe + RTT (pre-filter only);
    /// stage 2 is the Soar handshake vetting in the core. Only the
    /// Soar-verified list ever enters the remembered healthy list —
    /// the plain-DNS "responding" count never does. the
    /// scan now vets its own responders (stage 2) via a
    /// short-lived vetting client, so a scan produces a verified
    /// list — and the remembered list updates from it — whether
    /// or not the tunnel is running.
    ///
    /// Completion is watched by polling the throwaway tunnel's
    /// Stats directly — it reads the core synchronously and works
    /// while disconnected. The scan starts in a goroutine, so the
    /// first reads may still say false: wait up to 5s for it to be
    /// observed running, then until it stops, with a 240s cap so the
    /// state never sticks if the scan never starts or never reports
    /// back. (240s covers the worst case: 2,462 resolvers/
    /// 32 concurrent x 2s per-probe deadline is ~2.5 min for
    /// stage 1, plus up to 15s for the stage-2 Soar vetting.)
    /// Completion gives true when the scan finished.
    ///
    /// `silent` runs a background re-scan: it
    /// never publishes testScanRunning, so no UI state moves for
    /// it — matching Android's manual=false path.
    func testResolvers(silent: Bool = false, completion: ((Bool) -> Void)? = nil) {
        guard !testScanRunning && !backgroundScanRunning else {
            completion?(false)
            return
        }
        scanGeneration += 1
        let generation = scanGeneration
        let settings = AppSettings.shared
        if silent {
            backgroundScanRunning = true
        } else {
            testScanRunning = true
        }
        scanPaused = false
        scanTestedCount = 0
        scanTotalCount = 0
        scanRespondingCount = 0
        scanVerifiedResolvers = []
        scanVerifiedCount = 0
        scanListDropped = 0
        scanQueue.async { [weak self] in
            guard let self = self else { return }
            guard let tunnel = CoreNewTunnel() else {
                DispatchQueue.main.async {
                    if generation == self.scanGeneration {
                        if silent {
                            self.backgroundScanRunning = false
                        } else {
                            self.testScanRunning = false
                        }
                        completion?(false)
                    }
                }
                return
            }
            // Kept so Stop/Pause/Resume can reach the core
            // mid-scan; cleared when the scan finishes.
            self.setScanTunnel(tunnel)
            let discovery = settings.discoveryEnabled
            let probeCsv = discovery ? "" : settings.effectiveResolvers
            // the pool this scan
            // saves into — Built-in's, or this Custom/Import list's.
            let scanPoolId = settings.resolverPoolId
            // hand the selected server's credentials to
            // the scan's stage-2 vetting, so it can Soar-vet its
            // responders even before the first connect in this app
            // session (the Go core used to get them only from
            // Start). No active server → the Go side keeps
            // whatever it has (or nothing) and vetting returns
            // empty, as before.
            if let server = settings.activeServer {
                tunnel.setVetCredentials(server.zone, serverKeyB64: server.serverKeyB64, country: "IR", tcpMode: settings.tcpModeString)
            }
            tunnel.setProbeResolvers(probeCsv, discoveryEnabled: discovery)
            // scan over UDP or UDP + TCP (Settings).
            tunnel.setScanTransport(settings.scanTransportString)
            tunnel.testResolvers()
            let startedAt = Date()
            var sawRunning = false
            var finished = false
            // Last live progress published to the main thread, so
            // the stepper updates only when something changed.
            var lastTested = -1
            var lastTotal = -1
            var lastResponding = -1
            var lastVerified = -1
            var lastPaused = false
            while Date().timeIntervalSince(startedAt) < 240 {
                let snapshot = StatsSnapshot.fromStatsJSON(tunnel.stats())
                let running = snapshot?.scanRunning ?? false
                if running { sawRunning = true }
                if sawRunning && !running {
                    finished = true
                    break
                }
                if !sawRunning && Date().timeIntervalSince(startedAt) >= 5 { break }
                // Live stage-1 progress for the stepper: probes
                // completed/total, plus the responding count so
                // far, plus the paused flag. Read from the same
                // Stats JSON as the running flag, every 0.5s poll.
                // the stage-2 verified count too — the
                // Go core publishes scanVerified live on every vet
                // poll now, so the stepper's vetting count rises
                // during vetting instead of jumping 0 -> final.
                let tested = snapshot?.testedResolvers ?? 0
                let total = snapshot?.totalResolvers ?? 0
                let responding = snapshot?.respondingResolvers ?? 0
                let verified = snapshot?.scanVerifiedCount ?? 0
                let paused = snapshot?.scanPaused ?? false
                if tested != lastTested || total != lastTotal || responding != lastResponding || verified != lastVerified || paused != lastPaused {
                    lastTested = tested
                    lastTotal = total
                    lastResponding = responding
                    lastVerified = verified
                    lastPaused = paused
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self, generation == self.scanGeneration else { return }
                        self.scanTestedCount = tested
                        self.scanTotalCount = total
                        self.scanRespondingCount = responding
                        self.scanVerifiedCount = verified
                        self.scanPaused = paused
                    }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            // Timed out only when the scan was seen running and never
            // reported back within the 240s cap. When it never
            // started, the stats below are simply what the core has.
            let timedOut = sawRunning && !finished
            let final = StatsSnapshot.fromStatsJSON(tunnel.stats())
            try? tunnel.stop()
            DispatchQueue.main.async {
                guard generation == self.scanGeneration else { return }
                self.setScanTunnel(nil)
                self.scanRespondingCount = final?.respondingResolvers ?? 0
                // the SCAN's own vetted list (stage 2),
                // not the live client's paths.
                self.scanVerifiedResolvers = final?.scanVerifiedResolvers ?? []
                self.scanVerifiedCount = final?.scanVerifiedCount ?? 0
                self.scanListDropped = final?.resolverListDropped ?? 0
                for warning in final?.resolverListWarnings ?? [] {
                    SharedLog.append("Resolver list: \(warning)", level: .warn, tag: "VPNManager")
                }
                self.scanTestedCount = final?.testedResolvers ?? 0
                self.scanTotalCount = final?.totalResolvers ?? 0
                self.scanPaused = false
                if silent {
                    self.backgroundScanRunning = false
                } else {
                    self.testScanRunning = false
                }
                // Memory sync (Built-in only, verified only): the
                // scan's own vetted list MERGES into the stored
                // pool, so a resolver that drops
                // out of the scan is not forgotten — it stays
                // until the 30s loop evicts it or it goes stale.
                // An empty vetted list (nothing verified, or a
                // scan before the first connect) stores nothing.
                // every mode saves
                // into its own pool (Custom/Import per list).
                if let verified = final?.scanVerifiedResolvers, !verified.isEmpty {
                    ResolverHealthStore.forPool(scanPoolId).merge(verified.map {
                        RememberedResolver(addr: $0.addr, rttMs: Int($0.rttMs), checkedAtMs: 0, transport: $0.transport, loss: $0.loss)
                    })
                }
                // (iOS, Android live candidate
                // feed) While connected, hand the scan's verified
                // resolvers to the live session in the extension
                // (core AddDiscoveryCandidates), so Discovery vets them
                // now instead of on the next connect. The core dedups;
                // the network's own DNS never goes this way.
                if self.isConnected, let verified = final?.scanVerifiedResolvers, !verified.isEmpty {
                    let csv = verified.map { $0.addr }.joined(separator: ",")
                    self.sendNetTestMessage(ScanFeedMessage.prefix + csv) { _ in }
                }
                if timedOut {
                    SharedLog.append("Test resolvers timed out after 240s", level: .warn, tag: "VPNManager")
                }
                completion?(!timedOut)
            }
        }
    }

    /// Silent background re-scan . Runs only
    /// while connected, only in Built-in mode, only when the pool
    /// is thin (fewer than 32 fresh entries) or stale (not
    /// refreshed in 7 days), at most once a day, never while a
    /// manual scan (or another background scan) runs, and only
    /// when an active server exists — stage-2 vetting needs it.
    /// The scan itself is silent: no UI state moves for it.
    /// Called on app foreground and on connect, while connected.
    func maybeBackgroundRescan() {
        guard isConnected else { return }
        guard !testScanRunning && !backgroundScanRunning else { return }
        let settings = AppSettings.shared
        guard settings.resolverMode == .builtIn else { return }
        guard settings.activeServer != nil else { return }
        let store = ResolverHealthStore.shared
        let fresh = store.load()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        // The thin-pool threshold
        // (32-64) and the re-scan interval (12-48 h) follow the pool's
        // health and the last scan's yield (responding/tested; under
        // 100 tested counts as healthy): critical (< seed 24) or a poor
        // yield -> 64 and 12 h; low (< 48) or a weak yield -> 48 and
        // 24 h; otherwise 32 (seed + an 8-entry bench) and 48 h.
        // The live core keeps the last scan's counts in Stats.
        let tested = StatsStore.shared.testedResolvers
        let lastYield = tested >= 100
            ? Double(StatsStore.shared.respondingResolvers) / Double(tested) : 1.0
        let poolCritical = fresh.count < ResolverHealthStore.seedCount
        let poolLow = fresh.count < 48
        let yieldPoor = lastYield < 0.05
        let yieldWeak = lastYield < 0.2
        let minFresh = (poolCritical || yieldPoor) ? 64 : ((poolLow || yieldWeak) ? 48 : 32)
        let intervalH: Int64 = (poolCritical || yieldPoor) ? 12 : ((poolLow || yieldWeak) ? 24 : 48)
        let thin = fresh.count < minFresh
        let stale = nowMs - store.lastTestMs() > ResolverHealthStore.staleAfterMs
        guard thin || stale else { return }
        guard nowMs - store.lastBackgroundScanMs() >= intervalH * 60 * 60 * 1000 else { return }
        store.markBackgroundScan(nowMs: nowMs)
        SharedLog.append("Background re-scan: pool thin=\(thin) stale=\(stale) (\(fresh.count) fresh, threshold=\(minFresh), interval=\(intervalH)h, yield=\(String(format: "%.2f", lastYield)))", level: .info, tag: "VPNManager")
        testResolvers(silent: true)
    }

    /// Clears the displayed scan results (counts). Called when
    /// the resolver mode changes (Built-in <-> Custom), so a
    /// scan's results never linger under the other mode's
    /// heading.
    func clearScanResults() {
        scanTestedCount = 0
        scanTotalCount = 0
        scanRespondingCount = 0
        scanVerifiedResolvers = []
        scanVerifiedCount = 0
        scanListDropped = 0
    }

    /// Stops a running full scan (Stop button): the Go core cancels
    /// it — in-flight probes finish, no new probes launch, partial
    /// results kept. The polling loop above observes scanRunning go
    /// false and fetches the partial results, so the UI settles
    /// within ~2s. A no-op when no scan is running.
    func stopScan() {
        scanControlQueue.async { [weak self] in
            self?.currentScanTunnel()?.stopScan()
        }
    }

    /// Pauses a running full scan (Pause button): no new probe
    /// starts until resumeScan. Stop still wins over a pause.
    /// A no-op when no scan is running.
    func pauseScan() {
        scanControlQueue.async { [weak self] in
            self?.currentScanTunnel()?.pauseScan()
        }
    }

    /// Resumes a paused full scan.
    func resumeScan() {
        scanControlQueue.async { [weak self] in
            self?.currentScanTunnel()?.resumeScan()
        }
    }

}


// MARK: - Resolver list check
/// What the core will make of a Custom/Import resolver list.
struct ResolverListCheck: Equatable {
    var count: Int
    var dropped: Int
    var warnings: [String]
}

extension VPNManager {
    /// the core's own expansion of a resolver list, without
    /// a tunnel — gomobile `CoreCheckResolverList(_:)` (Go
    /// CheckResolverList), JSON {"count","dropped","warnings"}.
    /// nil for an empty list or an unparsable answer. Cheap (at most
    /// 5000 entries), but call it off the main thread.
    static func checkResolverList(_ csv: String) -> ResolverListCheck? {
        let trimmed = csv.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let raw = CoreCheckResolverList(trimmed)
        guard let data = raw.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return ResolverListCheck(
            count: (obj["count"] as? NSNumber)?.intValue ?? 0,
            dropped: (obj["dropped"] as? NSNumber)?.intValue ?? 0,
            warnings: (obj["warnings"] as? [String]) ?? [])
    }
}


// MARK: - Geo files
/// State of the downloaded Iran geo lists (core GeoFilesInfo JSON).
struct GeoFilesInfo: Equatable {
    var loaded: Bool
    var version: String
    var updatedAt: Date?
    var ranges: Int
    var domains: Int
    var updating: Bool
    /// Raw reason of the last failure: for the log only, never shown.
    var error: String
    /// That reason classified by the core (timeout, no_network, blocked,
    /// bad_file, storage, unknown); "" after success or from an old core.
    var errorCode: String
    var errorAtMs: Int64

    init?(json: String) {
        guard let data = json.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        loaded = o["loaded"] as? Bool ?? false
        version = o["version"] as? String ?? ""
        let ms = (o["updatedAt"] as? NSNumber)?.int64Value ?? 0
        updatedAt = ms > 0 ? Date(timeIntervalSince1970: TimeInterval(ms) / 1000) : nil
        ranges = (o["ranges"] as? NSNumber)?.intValue ?? 0
        domains = (o["domains"] as? NSNumber)?.intValue ?? 0
        updating = o["updating"] as? Bool ?? false
        error = o["error"] as? String ?? ""
        errorCode = o["errorCode"] as? String ?? ""
        errorAtMs = (o["errorAt"] as? NSNumber)?.int64Value ?? 0
    }
}

extension VPNManager {
    /// While connected the extension owns the lists (it downloads through
    /// the tunnel); while disconnected an idle Core tunnel in the app
    /// reads and updates the same shared folder, direct.
    private static var localGeoTunnel: CoreTunnel?
    /// errorAt of the last geo failure written to the log (main queue).
    private static var geoErrorLoggedAt: Int64 = 0

    /// The raw failure text goes to the log once per failure (keyed by
    /// its time); the Settings row shows only a localized line.
    private static func logGeoError(_ info: GeoFilesInfo?) {
        guard let i = info, !i.updating, !i.error.isEmpty, i.errorAtMs != geoErrorLoggedAt else { return }
        geoErrorLoggedAt = i.errorAtMs
        SharedLog.append("Geo files: update failed (\(i.errorCode.isEmpty ? "unknown" : i.errorCode)): \(i.error)", level: .error, tag: "VPNManager")
    }
    private static let geoQueue = DispatchQueue(label: "org.breakthebarriers.unbar.geo", qos: .utility)

    private static func localGeo(reload: Bool) -> CoreTunnel? {
        if localGeoTunnel == nil {
            localGeoTunnel = CoreNewTunnel()
            if let t = localGeoTunnel, let dir = GeoFiles.dir { t.setGeoDir(dir) }
        } else if reload, let t = localGeoTunnel, let dir = GeoFiles.dir,
                  !(GeoFilesInfo(json: t.geoFilesInfo())?.updating ?? false) {
            // The extension may have written newer files since.
            t.setGeoDir(dir)
        }
        return localGeoTunnel
    }

    private func sendGeoMessage(_ message: String, completion: @escaping (GeoFilesInfo?) -> Void) {
        guard let session = manager?.connection as? NETunnelProviderSession,
              let data = message.data(using: .utf8) else {
            completion(nil)
            return
        }
        do {
            try session.sendProviderMessage(data) { reply in
                let info = reply.flatMap { String(data: $0, encoding: .utf8) }.flatMap(GeoFilesInfo.init(json:))
                DispatchQueue.main.async {
                    Self.logGeoError(info)
                    completion(info)
                }
            }
        } catch {
            completion(nil)
        }
    }

    /// Current state of the geo lists, delivered on the main queue.
    func geoFilesInfo(reload: Bool = false, completion: @escaping (GeoFilesInfo?) -> Void) {
        if isConnected {
            sendGeoMessage(GeoFiles.messageInfo, completion: completion)
            return
        }
        Self.geoQueue.async {
            let info = Self.localGeo(reload: reload).flatMap { GeoFilesInfo(json: $0.geoFilesInfo()) }
            DispatchQueue.main.async {
                Self.logGeoError(info)
                completion(info)
            }
        }
    }

    /// "Update geo files": through the tunnel when connected, else direct.
    func updateGeoFiles(completion: @escaping (GeoFilesInfo?) -> Void) {
        if isConnected {
            sendGeoMessage(GeoFiles.messageUpdate, completion: completion)
            return
        }
        Self.geoQueue.async {
            let t = Self.localGeo(reload: false)
            _ = t?.updateGeoFiles()
            let info = t.flatMap { GeoFilesInfo(json: $0.geoFilesInfo()) }
            DispatchQueue.main.async { completion(info) }
        }
    }
}


// MARK: - Network test
struct NetTestRowModel: Codable, Equatable {
    var resolver = ""
    var system = false
    var plainUdp = ""
    var plainTcp = ""
    var zoneUdp = ""
    var zoneTcp = ""
    var zoneAaaa = ""
    var verified = false
    var transport = ""
    var recordType = ""
    var answerLimit = 0
    var tunnelRttMs: Int64 = 0

    enum CodingKeys: String, CodingKey {
        case resolver, system, plainUdp, plainTcp, zoneUdp, zoneTcp, zoneAaaa,
             verified, transport, recordType, answerLimit, tunnelRttMs
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        resolver = try c.decodeIfPresent(String.self, forKey: .resolver) ?? ""
        system = try c.decodeIfPresent(Bool.self, forKey: .system) ?? false
        plainUdp = try c.decodeIfPresent(String.self, forKey: .plainUdp) ?? ""
        plainTcp = try c.decodeIfPresent(String.self, forKey: .plainTcp) ?? ""
        zoneUdp = try c.decodeIfPresent(String.self, forKey: .zoneUdp) ?? ""
        zoneTcp = try c.decodeIfPresent(String.self, forKey: .zoneTcp) ?? ""
        zoneAaaa = try c.decodeIfPresent(String.self, forKey: .zoneAaaa) ?? ""
        verified = try c.decodeIfPresent(Bool.self, forKey: .verified) ?? false
        transport = try c.decodeIfPresent(String.self, forKey: .transport) ?? ""
        recordType = try c.decodeIfPresent(String.self, forKey: .recordType) ?? ""
        answerLimit = try c.decodeIfPresent(Int.self, forKey: .answerLimit) ?? 0
        tunnelRttMs = try c.decodeIfPresent(Int64.self, forKey: .tunnelRttMs) ?? 0
    }
}

struct NetTestSummaryModel: Codable, Equatable {
    var tested = 0
    var plainWorks = 0
    var zoneReach = 0
    var verified = 0
    var onlyAaaa = false
    var verdict = ""
    var recTcpMode = ""
    var recMaxAnswer = 0
    var hasRec = false
}

struct NetTestResultModel: Codable, Equatable {
    var running = false
    var stage = 0
    var canceled = false
    var noServer = false
    var rows: [NetTestRowModel] = []
    var summary = NetTestSummaryModel()
    var report = ""

    static func decode(_ json: String) -> NetTestResultModel? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(NetTestResultModel.self, from: data)
    }
}

/// Runs the network test and publishes its result. While the VPN is
/// connected the test runs in the extension (provider messages), which
/// is outside its own tunnel; while disconnected, in an idle Core
/// tunnel in the app. Read-only: changes no setting.
///
/// The network's own DNS servers (NetworkDNS) are tested first, like on
/// Android. While disconnected they are read from the system resolver
/// and remembered for this network (NetworkDnsStore, addresses only).
/// While connected the system resolver lists only the tunnel's DNS, so
/// the remembered list for this network is sent to the extension; with
/// none remembered, networkDnsSkipped tells the view to say so.
final class NetworkTestModel: ObservableObject {
    static let shared = NetworkTestModel()

    @Published private(set) var result: NetTestResultModel?
    @Published private(set) var running = false
    /// The last start, while connected, had no network DNS to test.
    @Published private(set) var networkDnsSkipped = false

    private var localTunnel: CoreTunnel?
    private var inExtension = false
    /// The network key at test start.
    private var testNetworkKey: String?
    private var generation = 0
    private let queue = DispatchQueue(label: "org.breakthebarriers.unbar.nettest", qos: .utility)

    /// Remembered pool for this network, then the user's own resolvers.
    private func resolversCsv() -> String {
        let settings = AppSettings.shared
        var list = Array(ResolverHealthStore.shared.freshAddrs().prefix(8))
        list += settings.effectiveResolvers
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("/") }
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }.joined(separator: ",")
    }

    func start(vpn: VPNManager, completion: @escaping (Bool) -> Void) {
        guard !running else { completion(false); return }
        let csv = resolversCsv()
        let networkKey = ResolverHealthStore.shared.currentNetworkKey()
        testNetworkKey = networkKey
        generation += 1
        let gen = generation
        if vpn.isConnected {
            inExtension = true
            // Empty with the VPN's DNS in place (SOCKS mode leaves the
            // network's own DNS here): then the list from the last test
            // on this network while disconnected.
            var system = NetworkDNS.systemServers()
            let fromStore = system.isEmpty
            if fromStore { system = NetworkDnsStore.shared.get(networkKey: networkKey) }
            let skipped = system.isEmpty
            let message = NetTestMessage.startMessage(resolversCsv: csv, systemCsv: system.joined(separator: ","))
            vpn.sendNetTestMessage(message) { [weak self] reply in
                guard let self = self else { return }
                let ok = reply.flatMap { String(data: $0, encoding: .utf8) } == "1"
                if ok {
                    self.networkDnsSkipped = skipped
                    let note = fromStore && !skipped ? " (remembered for this network)" : ""
                    SharedLog.append("Network test: \(system.count) network DNS" + note, level: .info, tag: "VPNManager")
                }
                completion(ok)
                if ok { self.running = true; self.poll(vpn: vpn, gen: gen, startedAt: Date()) }
            }
            return
        }
        inExtension = false
        let settings = AppSettings.shared
        let server = settings.activeServer
        let tcpMode = settings.tcpModeString
        queue.async { [weak self] in
            guard let self = self else { return }
            if self.localTunnel == nil { self.localTunnel = CoreNewTunnel() }
            guard let t = self.localTunnel else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            if let s = server {
                t.setVetCredentials(s.zone, serverKeyB64: s.serverKeyB64, country: "IR", tcpMode: tcpMode)
            }
            let system = NetworkDNS.systemServers()
            let ok = t.startNetworkTest(system.joined(separator: ","), resolversCsv: csv)
            if ok {
                // Kept for a test on this network while connected.
                NetworkDnsStore.shared.put(networkKey: networkKey, servers: system)
                SharedLog.append("Network test: \(system.count) network DNS", level: .info, tag: "VPNManager")
            }
            DispatchQueue.main.async {
                if ok { self.networkDnsSkipped = false }
                completion(ok)
                if ok { self.running = true; self.poll(vpn: vpn, gen: gen, startedAt: Date()) }
            }
        }
    }

    func stop(vpn: VPNManager) {
        if inExtension {
            vpn.sendNetTestMessage(NetTestMessage.stop) { _ in }
        } else {
            queue.async { [weak self] in self?.localTunnel?.stopNetworkTest() }
        }
    }

    private func poll(vpn: VPNManager, gen: Int, startedAt: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self = self, gen == self.generation else { return }
            let handle: (NetTestResultModel?) -> Void = { r in
                if let r = r { self.result = r }
                let done = (r.map { !$0.running && $0.stage > 0 } ?? false)
                    || Date().timeIntervalSince(startedAt) > 180
                if done {
                    self.running = false
                    // Remember
                    // which of this network's own DNS servers carried
                    // the tunnel, so the next connect here puts them
                    // first (SetNetworkResolvers). Only a finished,
                    // uncancelled test with a server counts, and only
                    // if the network did not change mid-test.
                    if let r = r, !r.running, !r.canceled, !r.noServer, r.stage >= 4 {
                        let key = ResolverHealthStore.shared.currentNetworkKey()
                        if key == self.testNetworkKey {
                            NetworkDnsStore.shared.putOk(networkKey: key,
                                servers: r.rows.filter { $0.system && $0.verified }.map { $0.resolver })
                        } else {
                            SharedLog.append("Network test: network changed mid-test; not saving network DNS", level: .warn, tag: "VPNManager")
                        }
                    }
                } else {
                    self.poll(vpn: vpn, gen: gen, startedAt: startedAt)
                }
            }
            if self.inExtension {
                vpn.sendNetTestMessage(NetTestMessage.result) { reply in
                    handle(reply.flatMap { String(data: $0, encoding: .utf8) }.flatMap(NetTestResultModel.decode))
                }
            } else {
                self.queue.async {
                    let r = self.localTunnel.flatMap { NetTestResultModel.decode($0.networkTestResult()) }
                    DispatchQueue.main.async { handle(r) }
                }
            }
        }
    }
}

extension VPNManager {
    /// Sends a raw provider message; the reply arrives on the main queue.
    func sendNetTestMessage(_ message: String, completion: @escaping (Data?) -> Void) {
        guard let session = manager?.connection as? NETunnelProviderSession,
              let data = message.data(using: .utf8) else {
            completion(nil)
            return
        }
        do {
            try session.sendProviderMessage(data) { reply in
                DispatchQueue.main.async { completion(reply) }
            }
        } catch {
            completion(nil)
        }
    }
}
