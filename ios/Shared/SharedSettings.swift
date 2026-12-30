// SharedSettings.swift — code shared by the Unbar app target and the
// UnbarTunnel Network Extension target.
//
// Everything the two processes exchange goes through the App Group
// (group.org.breakthebarriers.unbar): the app writes the tunnel
// configuration, the extension writes live stats and log lines. The
// SOCKS password is not stored in the App Group defaults: it lives in
// the Keychain under the App Group access group (SocksKeychain), which
// the extension reads at start — including an on-demand start with the
// app not running — so the saved provider configuration normally
// carries no password. Only if that Keychain write fails does the app
// fall back to putting the password in the provider configuration
// (otherwise SOCKS authentication would silently break). Config
// import/export never includes it.

import Foundation
import Darwin

/// The App Group shared by the app and the Network Extension.
enum AppGroup {
    static let identifier = "group.org.breakthebarriers.unbar"

    static var defaults: UserDefaults? {
        return UserDefaults(suiteName: identifier)
    }
}

/// Cross-process lock for App Group read-modify-write cycles. The app,
/// the tunnel extension and the widget all write shared defaults; an
/// in-process NSLock cannot stop two processes losing each other's
/// update, so the critical section is held with flock on a lock file
/// in the App Group container. Re-entrant on the same thread (nested
/// stores compose); if the container is unavailable the body simply
/// runs unlocked, as before.
enum AppGroupLock {
    private static let depthKey = "org.breakthebarriers.unbar.appGroupLockDepth"

    static func withLock<T>(_ body: () throws -> T) rethrows -> T {
        let thread = Thread.current
        let depth = (thread.threadDictionary[depthKey] as? NSNumber)?.intValue ?? 0
        if depth > 0 {
            thread.threadDictionary[depthKey] = NSNumber(value: depth + 1)
            defer { thread.threadDictionary[depthKey] = NSNumber(value: depth) }
            return try body()
        }
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.identifier) else {
            return try body()
        }
        let path = base.appendingPathComponent(".unbar.lock").path
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return try body() }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { return try body() }
        defer { flock(fd, LOCK_UN) }
        thread.threadDictionary[depthKey] = NSNumber(value: 1)
        defer { thread.threadDictionary.removeObject(forKey: depthKey) }
        return try body()
    }
}

/// One getifaddrs entry, copied out so callers never touch the raw
/// list. The single traversal behind MTU measurement, per-network
/// identity and LAN-address listing.
struct NetworkInterfaceEntry {
    var name: String
    var flags: Int32
    /// Address family (AF_INET/AF_INET6/AF_LINK), 0 when the entry
    /// has no address.
    var family: Int32
    /// Raw s_addr value (network byte order as stored), AF_INET only.
    var ipv4Address: UInt32 = 0
    var ipv4Netmask: UInt32?
    var ipv6Bytes: [UInt8] = []
    /// ifi_mtu from the AF_LINK entry, when present and positive.
    var mtu: Int?
}

enum NetworkInterfaces {
    static func all() -> [NetworkInterfaceEntry] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var out: [NetworkInterfaceEntry] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cursor {
            let ifa = ptr.pointee
            cursor = ifa.ifa_next
            var entry = NetworkInterfaceEntry(
                name: String(cString: ifa.ifa_name),
                flags: Int32(ifa.ifa_flags),
                family: ifa.ifa_addr.map { Int32($0.pointee.sa_family) } ?? 0)
            if let sa = ifa.ifa_addr {
                if entry.family == AF_INET {
                    entry.ipv4Address = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        $0.pointee.sin_addr.s_addr
                    }
                    if let mask = ifa.ifa_netmask {
                        entry.ipv4Netmask = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                            $0.pointee.sin_addr.s_addr
                        }
                    }
                } else if entry.family == AF_INET6 {
                    entry.ipv6Bytes = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                        var addr = $0.pointee.sin6_addr
                        return withUnsafeBytes(of: &addr) { Array($0) }
                    }
                } else if entry.family == AF_LINK, let data = ifa.ifa_data {
                    let mtu = Int(data.assumingMemoryBound(to: if_data.self).pointee.ifi_mtu)
                    if mtu > 0 { entry.mtu = mtu }
                }
            }
            out.append(entry)
        }
        return out
    }
}

/// Folder for the downloaded Iran geo lists, in the App Group
/// container so the app (Update button while disconnected) and the
/// extension (first-connect download, updates while connected) share it.
enum GeoFiles {
    static var dir: String? {
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.identifier) else { return nil }
        return base.appendingPathComponent("geo", isDirectory: true).path
    }

    /// Provider messages (app -> extension) while connected.
    static let messageInfo = "geo.info"
    static let messageUpdate = "geo.update"
}

/// Keys used in the shared UserDefaults.
enum SharedKey {
    /// JSON-encoded [Server] — the user's servers (zone + public key).
    static let servers = "servers"
    /// UUID string of the active server.
    static let activeServerId = "activeServerId"
    /// JSON-encoded AppSettingsSnapshot.
    static let settings = "settings"
    /// JSON-encoded [Subscription], written by the app.
    static let subscriptions = "subscriptions"
    /// JSON-encoded StatsSnapshot, written by the extension ~once a second.
    static let stats = "stats"
    /// Unix time of the last stats write.
    static let statsUpdatedAt = "statsUpdatedAt"
    /// [String] log lines, newest last, capped by SharedLog.
    static let logLines = "logLines"
    /// Last connection error message, for the status card.
    static let lastError = "lastError"
}

/// App -> extension: a finished scan's verified
/// resolvers for the live session ("scan.candidates:" + csv).
enum ScanFeedMessage {
    static let prefix = "scan.candidates:"
}

/// App switches kept in the App Group as plain keys.
enum SharedFlags {
    static let speedsInLiveActivity = "speedsInLiveActivity"
    static let diagnosticLogs = "diagnosticLogsEnabled"

    static var diagnosticLogsOn: Bool {
        return AppGroup.defaults?.bool(forKey: diagnosticLogs) ?? false
    }

    /// (Android TunnelManager homeVisible) Unix time the app last saw
    /// Home on screen (written about once a second while it is). The
    /// extension re-pings the live latency only while this is fresh,
    /// like Android pings only while Home is visible and the screen on.
    static let homeVisibleAt = "homeVisibleAt"

    static var homeVisibleNow: Bool {
        let at = AppGroup.defaults?.double(forKey: homeVisibleAt) ?? 0
        return Date().timeIntervalSince1970 - at < 5
    }

    /// (Android failover_switched notification) The server the
    /// extension switched to after the connected one went silent, and
    /// when (unix seconds). The app shows "Server not answering.
    /// Switched to …" for a short while.
    static let failoverNoticeName = "failoverNoticeName"
    static let failoverNoticeAt = "failoverNoticeAt"

    /// (Android mtu_live) The MTU Auto picked for this session; 0 when
    /// the MTU is set by hand or no session ran. This is the value
    /// actually applied to the TUN interface and Go tunstack.
    static let autoMtuInUse = "autoMtuInUse"
    /// The MTU Auto measured on the current physical interface for
    /// the next connection. Written by the extension on start and
    /// on every path change, and by the app on Settings
    /// open/resume while disconnected. Event-driven only.
    static let measuredAutoMtu = "measuredAutoMtu"
    /// (Android psiphon_known_regions) The last Psiphon egress-region
    /// list the core reported, comma-separated ISO codes. A reported
    /// list replaces it whole (reported-empty clears it); it is not a
    /// user choice, so it stays out of backups.
    static let psiphonKnownRegions = "psiphonKnownRegions"
}

/// App -> extension: Psiphon settings changed in the app; re-read the
/// settings snapshot and apply them to the live core (Android
/// applies a toggle / country change live, no reconnect).
enum PsiphonMessage {
    static let apply = "psiphon.apply"
}

/// A stored Psiphon region is "" (Auto, fastest) or one ISO alpha-2
/// code in upper case; anything else reads back as Auto (Android
/// validPsiphonRegion).
func validPsiphonRegion(_ raw: String?) -> String {
    let code = (raw ?? "").trimmingCharacters(in: .whitespaces).uppercased()
    guard code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return "" }
    return code
}

/// A reported Psiphon region list, cleaned the Android way: trimmed,
/// upper-cased, ISO alpha-2 only, de-duplicated, sorted.
func cleanPsiphonRegions(_ regions: [String]) -> [String] {
    return Array(Set(regions.map { validPsiphonRegion($0) }.filter { !$0.isEmpty })).sorted()
}

/// Resolver selection: the bundled list, or the user's own resolvers.
/// Built-in uses the bundled Iranian resolvers through discovery; Custom
/// uses only the resolvers typed in the settings field. Import
/// uses only the list imported from a .txt file: it behaves exactly
/// like Custom (no discovery, only its own list is scanned and used)
/// but keeps its own stored list, so switching between Custom and
/// Import never loses either one. The extension treats every mode
/// other than "builtIn" the same way, so it needs no change for it.
enum ResolverMode: String, Codable, CaseIterable {
    case builtIn
    case custom
    case imported = "import"

    /// Custom and Import: the user's own list, no discovery.
    var usesOwnList: Bool {
        return self != .builtIn
    }
}

/// VPN or SOCKS. VPN (Network Extension) is primary on iOS; SOCKS is
/// secondary — iOS backgrounding limits what a loopback SOCKS proxy can
/// do for other apps, so the UI says so.
enum ConnectionMode: String, Codable, CaseIterable {
    case vpn
    case socks
}

/// Everything the extension needs to start the tunnel, encoded as a
/// property-list dictionary in the NETunnelProviderProtocol
/// providerConfiguration. Keys are plain strings so both sides can read
/// them without sharing a binary format.
struct TunnelConfig: Codable {
    // Explicit so the tolerant decoder in the extension below can
    // reference it; encode(to:) remains synthesized from these keys.
    enum CodingKeys: String, CodingKey {
        case zone, serverKeyB64, resolverMode, resolvers, discoveryEnabled
        case candidates, probeResolvers, userCandidates, poolId, country
        case tcpMode, scanTransport, mtu, maxAnswer, mode, socksPort
        case socksUsername, socksPassword, socksPasswordInKeychain
        case bandwidthUp, bandwidthDown, geoBypass, bypassDomains
        case psiphonEnabled, psiphonRegion
    }

    var zone: String
    var serverKeyB64: String
    var resolverMode: String          // "builtIn" | "custom" | "import"
    var resolvers: String             // comma-separated "host:port", "" = bundled list via discovery
    var discoveryEnabled: Bool
    /// the rest of the remembered pool (pool
    /// minus the fast-start seed), comma-separated — the extension
    /// hands them to the core as Discovery candidates before
    /// Start. Empty in Custom mode (no pool) and when the pool
    /// holds only the seed.
    var candidates: String
    /// the list the Go core's 30s loop
    /// re-probes — the whole remembered pool in Built-in mode
    /// (it rotates 16 per round), the user's own resolvers in
    /// Custom mode.
    var probeResolvers: String
    /// Custom/Import with a saved
    /// pool: the rest of the pool, then the user's whole list — the
    /// core vets them with Soar Discovery (no bundled list) via
    /// SetUserCandidates. Empty in Built-in or with no pool yet.
    var userCandidates: String
    /// Which saved-resolver pool this session reads
    /// and writes: "" Built-in, else the Custom/Import list's pool id.
    var poolId: String
    var country: String               // ISO alpha-2, e.g. "IR"
    var tcpMode: String               // "auto" | "on"
    /// resolver scan transport, "udp" (default) or
    /// "udp+tcp" — the extension hands it to the core so the 30s
    /// pool probe uses the same transports as the scan.
    var scanTransport: String
    var mtu: Int                      // TUN MTU: 0 = Auto (measure interface MTU at connect), else 1280/1400/1500
    var maxAnswer: Int                // DNS answer-size cap: 0 = Auto (probe 512->1232), 1232 = manual top size, else a stored exact class size
    var mode: String                  // "vpn" | "socks"
    var socksPort: Int
    var socksUsername: String
    var socksPassword: String         // never exported; see socksPasswordInKeychain
    /// True when the saved provider configuration deliberately omits
    /// socksPassword because the extension must read it from the shared
    /// Keychain (SocksKeychain) at start. False in a configuration
    /// written by an older build, or when the Keychain write failed and
    /// the password had to travel in the configuration as a fallback.
    var socksPasswordInKeychain: Bool = false
    var bandwidthUp: Int64            // bytes/sec, 0 = unlimited
    var bandwidthDown: Int64          // bytes/sec, 0 = unlimited
    var geoBypass: Bool
    var bypassDomains: String         // comma-separated
    /// Psiphon inside the tunnel (1.1.0): default off. Region ""
    /// is Auto (fastest), else one ISO alpha-2 exit country. The
    /// extension hands both to the core (SetPsiphon) before start
    /// and again live on PsiphonMessage.apply.
    var psiphonEnabled: Bool = false
    var psiphonRegion: String = ""

    init(zone: String, serverKeyB64: String, resolverMode: String,
                resolvers: String, discoveryEnabled: Bool, country: String,
                tcpMode: String, mtu: Int, maxAnswer: Int = 0, mode: String, socksPort: Int,
                socksUsername: String, socksPassword: String,
                bandwidthUp: Int64, bandwidthDown: Int64,
                geoBypass: Bool, bypassDomains: String,
                candidates: String = "", probeResolvers: String = "",
                userCandidates: String = "", poolId: String = "",
                scanTransport: String = "udp", psiphonEnabled: Bool = false,
                psiphonRegion: String = "") {
        self.zone = zone
        self.serverKeyB64 = serverKeyB64
        self.resolverMode = resolverMode
        self.resolvers = resolvers
        self.discoveryEnabled = discoveryEnabled
        self.candidates = candidates
        self.probeResolvers = probeResolvers
        self.userCandidates = userCandidates
        self.poolId = poolId
        self.country = country
        self.tcpMode = tcpMode
        self.scanTransport = scanTransport
        self.mtu = mtu
        self.maxAnswer = maxAnswer
        self.mode = mode
        self.socksPort = socksPort
        self.socksUsername = socksUsername
        self.socksPassword = socksPassword
        self.bandwidthUp = bandwidthUp
        self.bandwidthDown = bandwidthDown
        self.geoBypass = geoBypass
        self.bypassDomains = bypassDomains
        self.psiphonEnabled = psiphonEnabled
        self.psiphonRegion = validPsiphonRegion(psiphonRegion)
    }

    /// Property-list dictionary for NETunnelProviderProtocol. Encoded
    /// through Codable so the field list lives in exactly one place
    /// (the stored properties above); every value is a plist type.
    /// With `includeSocksPassword` false the password key is omitted
    /// entirely and socksPasswordInKeychain is set, telling the
    /// extension to read the password from the shared Keychain.
    func asDictionary(includeSocksPassword: Bool = true) -> [String: Any] {
        var copy = self
        copy.socksPasswordInKeychain = !includeSocksPassword
        if !includeSocksPassword { copy.socksPassword = "" }
        guard let data = try? JSONEncoder().encode(copy),
              var dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return [:]
        }
        if !includeSocksPassword { dict.removeValue(forKey: "socksPassword") }
        return dict
    }

    static func fromDictionary(_ dict: [String: Any]) -> TunnelConfig? {
        guard dict["zone"] is String, dict["serverKeyB64"] is String,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              var config = try? JSONDecoder().decode(TunnelConfig.self, from: data) else {
            return nil
        }
        // A configuration with no password key at all (and no flag,
        // from a build that stripped it) also means Keychain.
        if dict["socksPassword"] == nil { config.socksPasswordInKeychain = true }
        return config
    }
}

extension TunnelConfig {
    /// Tolerant decode: a configuration saved by an older build lacks
    /// the newer keys; those default instead of failing the start.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        zone = try c.decode(String.self, forKey: .zone)
        serverKeyB64 = try c.decode(String.self, forKey: .serverKeyB64)
        resolverMode = try c.decodeIfPresent(String.self, forKey: .resolverMode) ?? "builtIn"
        resolvers = try c.decodeIfPresent(String.self, forKey: .resolvers) ?? ""
        discoveryEnabled = try c.decodeIfPresent(Bool.self, forKey: .discoveryEnabled) ?? true
        candidates = try c.decodeIfPresent(String.self, forKey: .candidates) ?? ""
        probeResolvers = try c.decodeIfPresent(String.self, forKey: .probeResolvers) ?? ""
        userCandidates = try c.decodeIfPresent(String.self, forKey: .userCandidates) ?? ""
        poolId = try c.decodeIfPresent(String.self, forKey: .poolId) ?? ""
        country = try c.decodeIfPresent(String.self, forKey: .country) ?? "IR"
        tcpMode = try c.decodeIfPresent(String.self, forKey: .tcpMode) ?? "auto"
        scanTransport = try c.decodeIfPresent(String.self, forKey: .scanTransport) ?? "udp"
        mtu = try c.decodeIfPresent(Int.self, forKey: .mtu) ?? 0
        maxAnswer = try c.decodeIfPresent(Int.self, forKey: .maxAnswer) ?? 0
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "vpn"
        socksPort = try c.decodeIfPresent(Int.self, forKey: .socksPort) ?? 1080
        socksUsername = try c.decodeIfPresent(String.self, forKey: .socksUsername) ?? ""
        socksPassword = try c.decodeIfPresent(String.self, forKey: .socksPassword) ?? ""
        socksPasswordInKeychain = try c.decodeIfPresent(Bool.self, forKey: .socksPasswordInKeychain) ?? false
        bandwidthUp = try c.decodeIfPresent(Int64.self, forKey: .bandwidthUp) ?? 0
        bandwidthDown = try c.decodeIfPresent(Int64.self, forKey: .bandwidthDown) ?? 0
        geoBypass = try c.decodeIfPresent(Bool.self, forKey: .geoBypass) ?? false
        bypassDomains = try c.decodeIfPresent(String.self, forKey: .bypassDomains) ?? ""
        psiphonEnabled = try c.decodeIfPresent(Bool.self, forKey: .psiphonEnabled) ?? false
        psiphonRegion = validPsiphonRegion(try c.decodeIfPresent(String.self, forKey: .psiphonRegion))
    }
}

/// One Soar-verified resolver path, as reported by the core's
/// Stats "verifiedResolvers" array: the address ("IP:53") with the
/// tunnel client's own smoothed round-trip time for that path, in ms.
/// Only Soar-verified paths ever enter the remembered healthy list —
/// a plain-DNS reply alone never counts as healthy.
struct VerifiedResolver: Codable, Equatable {
    var addr: String
    var rttMs: Int64
    /// which transports carried this resolver — "udp",
    /// "tcp" or "udp+tcp" (core Stats "transport"). nil = unknown
    /// (older core); the UI then shows no tag.
    var transport: String?
    /// The path's loss when the core measured
    /// it ("loss" key); nil when absent — never defaulted to 0, which
    /// would erase a stored loss.
    var loss: Double?

    init(addr: String, rttMs: Int64, transport: String? = nil, loss: Double? = nil) {
        self.addr = addr
        self.rttMs = rttMs
        self.transport = transport
        self.loss = loss
    }
}

/// One failed SOCKS dial from the core (diagnostic): sequence number
/// plus "addr: error", from Stats "dialErrors".
struct DialErrorEntry: Codable, Equatable {
    var seq: Int64
    var msg: String

    init(seq: Int64, msg: String) {
        self.seq = seq
        self.msg = msg
    }
}

/// One tunnel resolver path, as reported by the core's Stats
/// "pathStats" array (diagnostic). `rttMs` is converted from the
/// core's time.Duration (nanoseconds). `lastSuccess` is "" when the
/// path has never carried an authenticated answer.
struct SoarPathStat: Codable, Equatable {
    var resolver: String
    var transport: String
    var verified: Bool
    var suspended: Bool
    var rttMs: Int64
    var loss: Double
    var inflight: Int
    var window: Double
    var nameLen: Int
    var answerLimit: Int
    var successes: Int
    var lastSuccess: String
    /// the core's own "healthy" verdict (verified, usable
    /// now, not on a run of losses). Optional so a snapshot written
    /// by an older extension build still decodes.
    var healthy: Bool?

    init(resolver: String = "", transport: String = "", verified: Bool = false,
                suspended: Bool = false, rttMs: Int64 = 0, loss: Double = 0,
                inflight: Int = 0, window: Double = 0, nameLen: Int = 0,
                answerLimit: Int = 0, successes: Int = 0, lastSuccess: String = "",
                healthy: Bool? = nil) {
        self.resolver = resolver
        self.transport = transport
        self.verified = verified
        self.suspended = suspended
        self.rttMs = rttMs
        self.loss = loss
        self.inflight = inflight
        self.window = window
        self.nameLen = nameLen
        self.answerLimit = answerLimit
        self.successes = successes
        self.lastSuccess = lastSuccess
        self.healthy = healthy
    }
}

/// Live counters written by the extension (parsed from Core Tunnel.Stats
/// JSON) and read by the app once a second. `up`/`down` are cumulative
/// bytes since the tunnel started; the app derives speeds from deltas.
/// Keys mirror the Go core's Stats JSON exactly: "up", "down",
/// "rttMs", "state", "serverIP", "serverCountry", "geoError",
/// "healthyResolvers", "totalResolvers", "respondingResolvers",
/// "testedResolvers", "verifiedResolvers", "verifiedCount", "scanRunning", "dialErrors",
/// "activeStreams", "maxStreams", "socksUp", "socksDown",
/// "pipeStallUp", "pipeStallDown", "pathStats", "established",
/// "upLimit", "downLimit", "probeResolvers". Missing keys (older core) default to
/// zero/empty/false, never a crash.
struct StatsSnapshot: Codable {
    var up: Int64
    var down: Int64
    var rttMs: Int64
    var state: String        // "stopped" | "connecting" | "connected"
    var serverIP: String
    var serverCountry: String
    var geoError: String
    var healthyResolvers: Int   // Soar-verified count (never plain-DNS alone)
    var totalResolvers: Int
    var respondingResolvers: Int  // stage-1 plain-DNS count (weak signal)
    /// Probes completed in the current/most recent full scan
    /// (0 before any scan). Drives the live "tested X/total" of
    /// the scan stepper.
    var testedResolvers: Int
    var verifiedResolvers: [VerifiedResolver]
    var verifiedCount: Int
    /// the last scan's OWN Soar-vetted resolvers —
    /// the stage-2 result, independent of whether the tunnel
    /// is connected. verifiedResolvers/verifiedCount stay the
    /// LIVE client's paths (connection health); scanVerified*
    /// is what the scan stepper's stage 2 shows and what gets
    /// saved to the remembered list after a scan.
    var scanVerifiedResolvers: [VerifiedResolver]
    var scanVerifiedCount: Int
    // Background healthy probe: size of the Go core's background
    // probe list (the pool, minus any resolver evicted after 3
    // missed probes in a row). 0 on an older core (field missing).
    var healthyProbeCount: Int
    /// the Go core's current probe list itself
    /// (the pool minus evicted resolvers), from Stats
    /// "probeResolvers" — the merge drops stored resolvers that
    /// were handed to the core but are no longer in this list.
    /// Empty on an older core: evict nothing.
    var probeResolvers: [String]
    var scanRunning: Bool
    /// true while a running full scan is paused
    /// (Pause button). Defaults to false on an older snapshot.
    var scanPaused: Bool
    var dialErrors: [DialErrorEntry]
    var activeStreams: Int
    var maxStreams: Int
    var socksUp: Int64
    var socksDown: Int64
    var pipeStallUp: Bool
    var pipeStallDown: Bool
    var pathStats: [SoarPathStat]
    /// what the core left out of the custom/imported
    /// resolver list on the last Start/SetProbeResolvers —
    /// Stats "resolverListWarnings" (English reasons, for the log)
    /// and "resolverListDropped" (addresses not used: ranges larger
    /// than/20 skipped, or the list truncated to 5000). Empty/0
    /// on an older core.
    var resolverListWarnings: [String]
    var resolverListDropped: Int
    var established: Bool
    var upLimit: Int64
    var downLimit: Int64
    var updatedAt: TimeInterval
    /// The network's own DNS
    /// servers added for this session only (core SetNetworkResolvers):
    /// never stored in the saved-resolver pool.
    var networkResolvers: [String] = []
    /// Datagrams/DNS queries dropped
    /// by the core's inflight caps (Stats "udpDropped").
    var udpDropped: Int64 = 0
    /// (Android liveLatencyMs) What rttMs is: "204" = the live
    /// generate_204 ping through the tunnel, "dial" = the core's
    /// connect-time round trip (no live ping yet). "" when stopped.
    var rttProbe: String = ""
    /// The zone of the server this session runs on (after a failover
    /// switch, the server it switched to), so the app can save the
    /// live latency on the right server, like Android every 5 min.
    var sessionZone: String = ""
    /// Server liveness from the Go core's Stats
    /// ("serverSilentMs", "serverEverAuth") — the same fields Android
    /// parses in CoreTunnelBridge. serverSilentMs: how long the server
    /// has left the client's queries without an authenticated answer
    /// (0 while idle); serverEverAuth: whether the server ever
    /// authenticated this session. 0/false on an older snapshot —
    /// the display state then reads as "Authenticating…", never as a
    /// false "Protected".
    var serverSilentMs: Int64 = 0
    var serverEverAuth: Bool = false
    /// Psiphon inside the tunnel (1.1.0), from the core Stats
    /// "psiphon*" fields — the same fields Android parses in
    /// CoreTunnelBridge. psiphonRegion is the core's chosen region
    /// ("" = Auto); psiphonRegions is the egress list filtered to
    /// usable servers, meaningful only when psiphonRegionsReported
    /// (a reported-empty list clears the stored one; not-yet-reported
    /// keeps it). Exit IP/country are "" until Psiphon connects.
    var psiphonEnabled: Bool = false
    var psiphonConnected: Bool = false
    var psiphonRunning: Bool = false
    var psiphonAttempts: Int = 0
    var psiphonLastErr: String = ""
    var psiphonRegion: String = ""
    var psiphonRegions: [String] = []
    var psiphonRegionsReported: Bool = false
    var psiphonExitIP: String = ""
    var psiphonExitCountry: String = ""
    var psiphonProgress: String = ""

    init(up: Int64, down: Int64, rttMs: Int64, state: String,
                serverIP: String, updatedAt: TimeInterval,
                serverCountry: String = "", geoError: String = "",
                healthyResolvers: Int = 0, totalResolvers: Int = 0,
                respondingResolvers: Int = 0,
                testedResolvers: Int = 0,
                verifiedResolvers: [VerifiedResolver] = [],
                verifiedCount: Int = 0,
                scanVerifiedResolvers: [VerifiedResolver] = [],
                scanVerifiedCount: Int = 0,
                healthyProbeCount: Int = 0, probeResolvers: [String] = [],
                scanRunning: Bool = false,
                scanPaused: Bool = false,
                dialErrors: [DialErrorEntry] = [],
                activeStreams: Int = 0, maxStreams: Int = 0,
                socksUp: Int64 = 0, socksDown: Int64 = 0,
                pipeStallUp: Bool = false, pipeStallDown: Bool = false,
                pathStats: [SoarPathStat] = [], established: Bool = false,
                upLimit: Int64 = 0, downLimit: Int64 = 0,
                resolverListWarnings: [String] = [], resolverListDropped: Int = 0,
                serverSilentMs: Int64 = 0, serverEverAuth: Bool = false) {
        self.up = up
        self.down = down
        self.rttMs = rttMs
        self.state = state
        self.serverIP = serverIP
        self.serverCountry = serverCountry
        self.geoError = geoError
        self.healthyResolvers = healthyResolvers
        self.totalResolvers = totalResolvers
        self.respondingResolvers = respondingResolvers
        self.testedResolvers = testedResolvers
        self.verifiedResolvers = verifiedResolvers
        self.verifiedCount = verifiedCount
        self.scanVerifiedResolvers = scanVerifiedResolvers
        self.scanVerifiedCount = scanVerifiedCount
        self.healthyProbeCount = healthyProbeCount
        self.probeResolvers = probeResolvers
        self.scanRunning = scanRunning
        self.scanPaused = scanPaused
        self.dialErrors = dialErrors
        self.activeStreams = activeStreams
        self.maxStreams = maxStreams
        self.socksUp = socksUp
        self.socksDown = socksDown
        self.pipeStallUp = pipeStallUp
        self.pipeStallDown = pipeStallDown
        self.pathStats = pathStats
        self.resolverListWarnings = resolverListWarnings
        self.resolverListDropped = resolverListDropped
        self.established = established
        self.upLimit = upLimit
        self.downLimit = downLimit
        self.updatedAt = updatedAt
        self.serverSilentMs = serverSilentMs
        self.serverEverAuth = serverEverAuth
    }

    static func fromStatsJSON(_ json: String) -> StatsSnapshot? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return nil
        }
        func int64(_ key: String) -> Int64 {
            return (obj[key] as? NSNumber)?.int64Value ?? 0
        }
        func int(_ key: String) -> Int {
            return (obj[key] as? NSNumber)?.intValue ?? 0
        }
        func str(_ key: String) -> String {
            return (obj[key] as? String) ?? ""
        }
        func bool(_ key: String) -> Bool {
            return (obj[key] as? Bool) ?? false
        }
        // True wire payload bytes ("wireUp"/"wireDown":
        // acked upstream + data-answer downstream) when the core
        // reports them; fall back to the countingConn totals
        // ("up"/"down") on an older core.
        func wire(_ wireKey: String, _ legacyKey: String) -> Int64 {
            return (obj[wireKey] as? NSNumber)?.int64Value ?? int64(legacyKey)
        }
        var verified: [VerifiedResolver] = []
        if let arr = obj["verifiedResolvers"] as? [[String: Any]] {
            for item in arr {
                guard let addr = item["addr"] as? String, !addr.isEmpty else { continue }
                verified.append(VerifiedResolver(
                    addr: addr,
                    rttMs: (item["rttMs"] as? NSNumber)?.int64Value ?? 0,
                    transport: (item["transport"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    loss: (item["loss"] as? NSNumber)?.doubleValue))
            }
        }
        // the last scan's own vetted list, same shape.
        var scanVerified: [VerifiedResolver] = []
        if let arr = obj["scanVerified"] as? [[String: Any]] {
            for item in arr {
                guard let addr = item["addr"] as? String, !addr.isEmpty else { continue }
                scanVerified.append(VerifiedResolver(
                    addr: addr,
                    rttMs: (item["rttMs"] as? NSNumber)?.int64Value ?? 0,
                    transport: (item["transport"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    loss: (item["loss"] as? NSNumber)?.doubleValue))
            }
        }
        var dialErrors: [DialErrorEntry] = []
        // the core's current probe list, as a
        // plain string array — missing on an older core.
        let probeResolvers = obj["probeResolvers"] as? [String] ?? []
        if let arr = obj["dialErrors"] as? [[String: Any]] {
            for item in arr {
                guard let msg = item["msg"] as? String, !msg.isEmpty,
                      let seq = (item["seq"] as? NSNumber)?.int64Value else { continue }
                dialErrors.append(DialErrorEntry(seq: seq, msg: msg))
            }
        }
        var pathStats: [SoarPathStat] = []
        if let arr = obj["pathStats"] as? [[String: Any]] {
            for item in arr {
                let lastSuccess = (item["last_success"] as? String ?? "")
                pathStats.append(SoarPathStat(
                    resolver: item["resolver"] as? String ?? "",
                    transport: item["transport"] as? String ?? "",
                    verified: item["verified"] as? Bool ?? false,
                    suspended: item["suspended"] as? Bool ?? false,
                    // Go time.Duration is nanoseconds.
                    rttMs: ((item["rtt"] as? NSNumber)?.int64Value ?? 0) / 1_000_000,
                    loss: (item["loss"] as? NSNumber)?.doubleValue ?? 0,
                    inflight: (item["inflight"] as? NSNumber)?.intValue ?? 0,
                    window: (item["window"] as? NSNumber)?.doubleValue ?? 0,
                    nameLen: (item["name_len"] as? NSNumber)?.intValue ?? 0,
                    answerLimit: (item["answer_limit"] as? NSNumber)?.intValue ?? 0,
                    successes: (item["successes"] as? NSNumber)?.intValue ?? 0,
                    lastSuccess: lastSuccess.hasPrefix("0001") ? "" : lastSuccess,
                    healthy: item["healthy"] as? Bool))
            }
        }
        var snap = StatsSnapshot(
            up: wire("wireUp", "up"),
            down: wire("wireDown", "down"),
            rttMs: int64("rttMs"),
            state: str("state").isEmpty ? "stopped" : str("state"),
            serverIP: str("serverIP"),
            updatedAt: Date().timeIntervalSince1970,
            serverCountry: str("serverCountry"),
            geoError: str("geoError"),
            healthyResolvers: int("healthyResolvers"),
            totalResolvers: int("totalResolvers"),
            respondingResolvers: int("respondingResolvers"),
            testedResolvers: int("testedResolvers"),
            verifiedResolvers: verified,
            verifiedCount: int("verifiedCount"),
            scanVerifiedResolvers: scanVerified,
            scanVerifiedCount: int("scanVerifiedCount"),
            healthyProbeCount: int("healthyProbeCount"),
            probeResolvers: probeResolvers,
            scanRunning: bool("scanRunning"),
            scanPaused: bool("scanPaused"),
            dialErrors: dialErrors,
            activeStreams: int("activeStreams"),
            maxStreams: int("maxStreams"),
            socksUp: int64("socksUp"),
            socksDown: int64("socksDown"),
            pipeStallUp: bool("pipeStallUp"),
            pipeStallDown: bool("pipeStallDown"),
            pathStats: pathStats,
            established: bool("established"),
            upLimit: int64("upLimit"),
            downLimit: int64("downLimit"),
            resolverListWarnings: (obj["resolverListWarnings"] as? [String]) ?? [],
            resolverListDropped: int("resolverListDropped")
        )
        snap.networkResolvers = obj["networkResolvers"] as? [String] ?? []
        snap.udpDropped = int64("udpDropped")
        snap.serverSilentMs = int64("serverSilentMs")
        snap.serverEverAuth = bool("serverEverAuth")
        snap.psiphonEnabled = bool("psiphonEnabled")
        snap.psiphonConnected = bool("psiphonConnected")
        snap.psiphonRunning = bool("psiphonRunning")
        snap.psiphonAttempts = int("psiphonAttempts")
        snap.psiphonLastErr = str("psiphonLastErr")
        snap.psiphonRegion = validPsiphonRegion(str("psiphonRegion"))
        snap.psiphonRegions = cleanPsiphonRegions(obj["psiphonRegions"] as? [String] ?? [])
        snap.psiphonRegionsReported = bool("psiphonRegionsReported")
        snap.psiphonExitIP = str("psiphonExitIP")
        snap.psiphonExitCountry = validPsiphonRegion(str("psiphonExitCountry"))
        snap.psiphonProgress = str("psiphonProgress")
        return snap
    }

    func encode() -> Data? {
        return try? JSONEncoder().encode(self)
    }

    static func decode(_ data: Data) -> StatsSnapshot? {
        return try? JSONDecoder().decode(StatsSnapshot.self, from: data)
    }

    // Tolerant decode: a snapshot written by an older build lacks the
    // newer keys; those default instead of failing the whole decode.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        up = try c.decodeIfPresent(Int64.self, forKey: .up) ?? 0
        down = try c.decodeIfPresent(Int64.self, forKey: .down) ?? 0
        rttMs = try c.decodeIfPresent(Int64.self, forKey: .rttMs) ?? 0
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "stopped"
        serverIP = try c.decodeIfPresent(String.self, forKey: .serverIP) ?? ""
        serverCountry = try c.decodeIfPresent(String.self, forKey: .serverCountry) ?? ""
        geoError = try c.decodeIfPresent(String.self, forKey: .geoError) ?? ""
        healthyResolvers = try c.decodeIfPresent(Int.self, forKey: .healthyResolvers) ?? 0
        totalResolvers = try c.decodeIfPresent(Int.self, forKey: .totalResolvers) ?? 0
        respondingResolvers = try c.decodeIfPresent(Int.self, forKey: .respondingResolvers) ?? 0
        testedResolvers = try c.decodeIfPresent(Int.self, forKey: .testedResolvers) ?? 0
        verifiedResolvers = try c.decodeIfPresent([VerifiedResolver].self, forKey: .verifiedResolvers) ?? []
        verifiedCount = try c.decodeIfPresent(Int.self, forKey: .verifiedCount) ?? 0
        // the last scan's own vetted list — added with
        // the properties; the decoder must init them too, or
        // the compiler rejects the initializer.
        scanVerifiedResolvers = try c.decodeIfPresent([VerifiedResolver].self, forKey: .scanVerifiedResolvers) ?? []
        scanVerifiedCount = try c.decodeIfPresent(Int.self, forKey: .scanVerifiedCount) ?? 0
        healthyProbeCount = try c.decodeIfPresent(Int.self, forKey: .healthyProbeCount) ?? 0
        probeResolvers = try c.decodeIfPresent([String].self, forKey: .probeResolvers) ?? []
        scanRunning = try c.decodeIfPresent(Bool.self, forKey: .scanRunning) ?? false
        scanPaused = try c.decodeIfPresent(Bool.self, forKey: .scanPaused) ?? false
        dialErrors = try c.decodeIfPresent([DialErrorEntry].self, forKey: .dialErrors) ?? []
        activeStreams = try c.decodeIfPresent(Int.self, forKey: .activeStreams) ?? 0
        maxStreams = try c.decodeIfPresent(Int.self, forKey: .maxStreams) ?? 0
        socksUp = try c.decodeIfPresent(Int64.self, forKey: .socksUp) ?? 0
        socksDown = try c.decodeIfPresent(Int64.self, forKey: .socksDown) ?? 0
        pipeStallUp = try c.decodeIfPresent(Bool.self, forKey: .pipeStallUp) ?? false
        pipeStallDown = try c.decodeIfPresent(Bool.self, forKey: .pipeStallDown) ?? false
        pathStats = try c.decodeIfPresent([SoarPathStat].self, forKey: .pathStats) ?? []
        resolverListWarnings = try c.decodeIfPresent([String].self, forKey: .resolverListWarnings) ?? []
        resolverListDropped = try c.decodeIfPresent(Int.self, forKey: .resolverListDropped) ?? 0
        established = try c.decodeIfPresent(Bool.self, forKey: .established) ?? false
        upLimit = try c.decodeIfPresent(Int64.self, forKey: .upLimit) ?? 0
        downLimit = try c.decodeIfPresent(Int64.self, forKey: .downLimit) ?? 0
        updatedAt = try c.decodeIfPresent(TimeInterval.self, forKey: .updatedAt) ?? 0
        networkResolvers = try c.decodeIfPresent([String].self, forKey: .networkResolvers) ?? []
        udpDropped = try c.decodeIfPresent(Int64.self, forKey: .udpDropped) ?? 0
        rttProbe = try c.decodeIfPresent(String.self, forKey: .rttProbe) ?? ""
        sessionZone = try c.decodeIfPresent(String.self, forKey: .sessionZone) ?? ""
        serverSilentMs = try c.decodeIfPresent(Int64.self, forKey: .serverSilentMs) ?? 0
        serverEverAuth = try c.decodeIfPresent(Bool.self, forKey: .serverEverAuth) ?? false
        psiphonEnabled = try c.decodeIfPresent(Bool.self, forKey: .psiphonEnabled) ?? false
        psiphonConnected = try c.decodeIfPresent(Bool.self, forKey: .psiphonConnected) ?? false
        psiphonRunning = try c.decodeIfPresent(Bool.self, forKey: .psiphonRunning) ?? false
        psiphonAttempts = try c.decodeIfPresent(Int.self, forKey: .psiphonAttempts) ?? 0
        psiphonLastErr = try c.decodeIfPresent(String.self, forKey: .psiphonLastErr) ?? ""
        psiphonRegion = validPsiphonRegion(try c.decodeIfPresent(String.self, forKey: .psiphonRegion))
        psiphonRegions = cleanPsiphonRegions(try c.decodeIfPresent([String].self, forKey: .psiphonRegions) ?? [])
        psiphonRegionsReported = try c.decodeIfPresent(Bool.self, forKey: .psiphonRegionsReported) ?? false
        psiphonExitIP = try c.decodeIfPresent(String.self, forKey: .psiphonExitIP) ?? ""
        psiphonExitCountry = validPsiphonRegion(try c.decodeIfPresent(String.self, forKey: .psiphonExitCountry))
        psiphonProgress = try c.decodeIfPresent(String.self, forKey: .psiphonProgress) ?? ""
    }
}


// MARK: - Per-network settings
/// TCP mode and DNS answer size that a network test found working on
/// one network, saved only when the user taps "Use for this network".
/// The extension uses them on every connect on that network; other
/// networks keep the global Settings. Never saved silently. Keyed with
/// the same keyed-hash network id as the resolver pools, so no Wi-Fi
/// name or carrier code is stored. At most 16 networks, oldest first out.
final class NetworkSettingsStore {
    static let shared = NetworkSettingsStore()
    static let maxNetworks = 16
    private static let key = "networkSettings"

    struct Entry: Codable, Equatable {
        var tcpOn: Bool
        var maxAnswer: Int
        var savedAtMs: Int64
    }

    private let lock = NSLock()

    private func load() -> [String: Entry] {
        guard let data = AppGroup.defaults?.data(forKey: Self.key),
              let map = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return map
    }

    private func save(_ map: [String: Entry]) {
        if let data = try? JSONEncoder().encode(map) {
            AppGroup.defaults?.set(data, forKey: Self.key)
        }
    }

    func get(networkKey: String?) -> Entry? {
        guard let k = networkKey else { return nil }
        lock.lock(); defer { lock.unlock() }
        return load()[k]
    }

    func put(networkKey: String, tcpOn: Bool, maxAnswer: Int) {
        lock.lock(); defer { lock.unlock() }
        AppGroupLock.withLock { putLocked(networkKey: networkKey, tcpOn: tcpOn, maxAnswer: maxAnswer) }
    }

    private func putLocked(networkKey: String, tcpOn: Bool, maxAnswer: Int) {
        var map = load()
        map[networkKey] = Entry(tcpOn: tcpOn, maxAnswer: maxAnswer,
                                savedAtMs: Int64(Date().timeIntervalSince1970 * 1000))
        while map.count > Self.maxNetworks,
              let oldest = map.min(by: { $0.value.savedAtMs < $1.value.savedAtMs })?.key {
            map.removeValue(forKey: oldest)
        }
        save(map)
    }

    func remove(networkKey: String?) {
        guard let k = networkKey else { return }
        lock.lock(); defer { lock.unlock() }
        AppGroupLock.withLock {
            var map = load()
            if map.removeValue(forKey: k) != nil { save(map) }
        }
    }
}

/// Network-test provider messages (app -> extension) while
/// connected: the test then runs in the extension, outside its own tunnel.
enum NetTestMessage {
    /// "nettest.start\n<resolvers csv>\n<network DNS csv>". The third
    /// line is the network's own DNS servers ("ip:53"/
    /// "[ipv6]:53", tested first and marked); it may be empty or absent,
    /// and the extension then tests no network DNS.
    static let start = "nettest.start"

    /// Builds the start message.
    static func startMessage(resolversCsv: String, systemCsv: String) -> String {
        return start + "\n" + resolversCsv + "\n" + systemCsv
    }

    /// (resolvers csv, network DNS csv) of a start message; missing lines are "".
    static func parseStart(_ message: String) -> (resolvers: String, system: String) {
        let lines = message.components(separatedBy: "\n")
        let resolvers = lines.count > 1 ? lines[1] : ""
        let system = lines.count > 2 ? lines[2] : ""
        return (resolvers, system)
    }

    static let stop = "nettest.stop"
    static let result = "nettest.result"
}

/// MTU Auto measurement shared by the app (Settings display while
/// disconnected) and the extension (the value applied at tunnel
/// start), so both measure the same way: mirror the active physical
/// interface MTU, clamped to [1280, 1500], 1280 fallback. No
/// encapsulation overhead is subtracted: inner IP packets are
/// terminated by the local stack and their TCP streams cross the
/// DNS tunnel, so an inner packet is never wrapped in an outer
/// packet. This is the local interface MTU, not a measured
/// end-to-end path MTU.
enum AutoMtu {
    static let fallback = 1280

    static func resolve(setting: Int, interfaceName: String? = nil) -> Int {
        if setting != 0 { return setting }
        return measured(interfaceName: interfaceName)
    }

    static func measured(interfaceName: String? = nil) -> Int {
        let ifaceMtu = readInterfaceMtu(preferred: interfaceName)
        return min(max(ifaceMtu ?? fallback, 1280), 1500)
    }

    /// Read an interface MTU via getifaddrs: the AF_LINK entry's
    /// if_data carries ifi_mtu. When `preferred` (the active
    /// physical interface from NWPathMonitor) is given, only that
    /// interface is used — never our own utun. With no name, only a
    /// physical-looking interface (en* Wi-Fi/wired, pdp_ip*
    /// cellular) is accepted.
    static func readInterfaceMtu(preferred: String? = nil) -> Int? {
        for entry in NetworkInterfaces.all() where entry.family == AF_LINK {
            let wanted = preferred.map { entry.name == $0 }
                ?? (entry.name.hasPrefix("en") || entry.name.hasPrefix("pdp_ip"))
            if wanted, let mtu = entry.mtu { return mtu }
        }
        return nil
    }
}
