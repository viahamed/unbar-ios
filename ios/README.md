# Unbar — iOS app

SwiftUI app + Network Extension + WidgetKit extension for iOS 14 and
later (version 1.1.2, build 139). It uses the same shared Go core as
the Android app (`../core`, with the vendored Soar fork in
`../third_party/soar`), compiled with gomobile as an `.xcframework`.
`../core` and `../third_party/soar` are byte-identical to the Android
repository; `../tools/sync_core.py --check` verifies them against the
committed SHA-256 manifest.

**Not yet verified on a real device.** So far the app is checked by
the Linux-side verifier below and by unsigned simulator builds; a
signed device build needs Apple credentials (developer account,
certificate, provisioning profiles). Custom main/accent colours are
implemented in code through the two-layer palette, likewise not yet
device-verified. The app is not on the App Store or TestFlight.

Version 1.1.2 syncs the app with Android 1.1.2: the shared core with
Soar v0.2.7 (server-side changes, wire unchanged), and the 1.1.1 app
changes as far as iOS allows — VoiceOver labels, values, actions and
connection announcements (`Unbar/Sources/Views/A11y.swift`), a High
contrast theme (iOS 17+: forces the scene's accessibility-contrast
trait to high so the asset catalog's high-contrast colours apply, and
the palette drops custom colours; on older iOS the choice is hidden),
the logo in the Servers and Settings top bars, "Fastest" as the name of
Psiphon's default exit, the logo orange #F7853A in the dark theme too,
and Guide text updates. Android's fade of the top and bottom bars while
scrolling is not ported (the iOS bars are already see-through over the
content). The phone's own Increase Contrast setting also picks the
high-contrast named colours in light mode.

Version 1.1.0 synced the app with Android 1.1.0: Psiphon inside the
Unbar tunnel (TCP only, fail-closed, off by default, Show on Home on
by default, Fastest as the default exit), 2,635 built-in
resolvers with a stored pool of at most 96, a collapsible
Subscription card, faster connect, the fuller Network test (forged
DNS answers and direct TCP/443), and scrubbed log copy/share. Like
the rest of the iOS app, these are simulator-only so far and not yet
verified on a real device.

## Build

```sh
# From the repo root, on macOS with Xcode and Go installed:
cd core && gomobile bind -target ios -o ../ios/UnbarCore.xcframework .
cd ../ios
xcodebuild -project Unbar.xcodeproj -scheme Unbar \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

CI (`.github/workflows/build.yml`) is **manual only**
(`workflow_dispatch` — pushes never trigger a build). A manual run
does the Linux-side verification, the core-manifest and
generated-project drift checks, `go vet` + `go test` in `../core`,
then the unsigned simulator build above on a macOS runner. That build
produces no installable IPA. **There is no macOS/Xcode on the Linux
VM, so the app cannot be compiled locally.** On Linux the project is
checked as far as possible: the `project.pbxproj` parses as a valid
OpenStep plist and every reference resolves (`tools/verify_ios.py`),
all Swift files have balanced delimiters and use only iOS 14 APIs,
every localized string exists in both languages, the vendored Soar
copy is present, and `core/` + `third_party/soar/` match their
manifest. Run `python3 tools/verify_ios.py` after changing anything.

To regenerate the Xcode project after adding/removing files:

```sh
cd ios
python3 tools/generate_project.py   # also re-runs the existence checks
```

## Structure

56 Swift files in total: 44 in the app target's tree (2 delegates +
9 Models + 12 VPN + 21 Views), 6 Shared, 2 SharedWidget, 3 tunnel,
1 widget.

```
Unbar.xcodeproj/              generated (see tools/generate_project.py)
  project.pbxproj
  xcshareddata/xcschemes/Unbar.xcscheme
Unbar/                        app target (bundle org.breakthebarriers.unbar)
  AppDelegate.swift           @UIApplicationMain (delegate lifecycle)
  SceneDelegate.swift         hosts the SwiftUI root, handles unbar:// links
  Info.plist                  scene manifest, unbar URL scheme, localizations,
                              camera usage (QR scan), Live Activities
  Unbar.entitlements          App Group only
  Assets.xcassets/            AppIcon (light + dark, incl. dark 1024
                              marketing icon), Logo, palette colorsets
                              (AppBackground, Surface, SurfaceVariant,
                              BrandBlue, BrandOrange, HeroBlue,
                              CapsuleBlue, AccentColor, ...), each with a
                              dark appearance. BrandBlue/BrandOrange are
                              the fixed brand colours; UI code goes
                              through the primary/accent palette so
                              custom colours apply
  LaunchScreen.storyboard
  en.lproj/ fa.lproj/         Localizable.strings (every string, both languages)
  Sources/
    Models/  (9)              AppSettings, Backup, ConnectionHistoryStore,
                              LocalizationManager, Palette (two-layer
                              primary/accent colours), Server,
                              Subscription, TabRouter, ThemeManager
    VPN/     (12)             AppUpdateChecker, ConfigCodec, DisplayStatus,
                              KeychainHelper, ResolverFileImport,
                              ResolverNormalization, ServerValidation,
                              StatsStore, SubscriptionFetcher,
                              SubscriptionStore, SystemSurfaces, VPNManager
    Views/   (15)             AboutView, Components, ContentView,
                              HistoryView, HomeView, LogsView, QRCodeView,
                              QRScannerView, ResolverImportView,
                              ServerEditView, ServersView, SettingsView,
                              ShareSection, StatIcons, UnbarDialog
Shared/  (6)                  compiled into app + tunnel (2 of them also
                              into the widget)
  SharedSettings.swift        App Group id, TunnelConfig, StatsSnapshot
  SharedLog.swift             capped shared log (500 entries)
  ConnectionShare.swift       hotspot/Wi-Fi sharing config + Keychain
  NetworkDNS.swift            the network's own DNS servers (libresolv)
  ResolverHealthStore.swift   per-network working-resolver memory
  WidgetState.swift           state the widget/Live Activity displays
  CResolv/                    module map for libresolv
SharedWidget/  (2)            compiled into app + widget
  ToggleVPNIntent.swift       App Intent behind the widget/Live Activity
                              connect/disconnect button (iOS 16+)
  UnbarActivityAttributes.swift  Live Activity attributes (iOS 16.1+)
UnbarTunnel/  (3)             extension target (org.breakthebarriers.unbar.UnbarTunnel)
  PacketTunnelProvider.swift  NEPacketTunnelProvider: starts the Go core,
                              attaches the TUN fd, applies network settings
  ScreenProbe.swift           screen on/off for the core's power saving
  ShareController.swift       runs the sharing proxy inside the extension
  Info.plist                  packet-tunnel NSExtension
  UnbarTunnel.entitlements    packet-tunnel-provider + App Group
UnbarWidget/  (1)             widget target (org.breakthebarriers.unbar.UnbarWidget)
  UnbarWidget.swift           home-screen widget (iOS 14+) + Live Activity
                              (iOS 16.1+), in one WidgetBundle
  Assets.xcassets/            widget colours, wordmark, notification icon
  en.lproj/ fa.lproj/         widget gallery strings
  Info.plist / UnbarWidget.entitlements   App Group only
tools/
  generate_project.py         generates the .xcodeproj (deterministic UUIDs);
                              includes PrivacyInfo.xcprivacy per target
                              and InfoPlist.strings when present on disk
  verify_ios.py               Linux-side verification (see above)
../tools/
  sync_core.py                core/ + third_party/soar sync + manifest check
  core-manifest.sha256        committed SHA-256 manifest of the shared core
```

## How the processes talk

* **App Group** `group.org.breakthebarriers.unbar` (shared UserDefaults):
  the app stores servers + settings; the extension reads the tunnel
  config from the `NETunnelProviderProtocol` provider configuration and
  writes live stats (`StatsSnapshot`) and log lines back.
* **App → extension:** `VPNManager` configures a
  `NETunnelProviderManager` (bundle id
  `org.breakthebarriers.unbar.UnbarTunnel`) and starts/stops it.
* **Extension → app:** stats JSON once a second; the app derives
  speeds from deltas and accumulates daily/monthly usage.
* **Widget / Live Activity:** reads the connection state
  (`WidgetState`) from the App Group; its connect/disconnect button
  runs `ToggleVPNIntent` in the app process.
* **Server testing / auto-select fastest:** the app also links the Core
  framework and runs a throwaway tunnel in its own process (Start +
  Test + Stop, no TUN) — that is how "Test" and "Auto-select fastest"
  work without involving the extension.

## The Go core API

Package `core` → framework `Core`, class `CoreTunnel`, constructor
`CoreNewTunnel() -> CoreTunnel?`. `core/tunnel.go` alone exports
**30 `Tunnel` methods** (plus the package functions `NewTunnel` and
`CheckResolverList`); the other core files add 12 more `Tunnel`
methods (`SetGeoDir`, `UpdateGeoFiles`, `GeoFilesInfo`,
`SetNetworkResolvers`, `StartNetworkTest`, `StopNetworkTest`,
`NetworkTestResult`, `StartShare`, `SetShareAllowedLocal`,
`StopShare`, `ShareClients`, `FetchHTTPS`), for 42 in total, plus
`SetCrashFile` and the `FailoverPolicy` type. The most-used ones:

| Go | Swift (gomobile-generated) |
| --- | --- |
| `NewTunnel()` | `CoreNewTunnel()` |
| `Start(zone, serverKeyB64, resolvers, discoveryEnabled, country, tcpMode)` | `start(_:serverKeyB64:resolvers:discoveryEnabled:country:tcpMode:) throws` |
| `AttachTun(fd int)` | `attachTun(_: Int) throws` |
| `DetachTun()` | `detachTun() throws` |
| `StartSocks(port, username, password)` | `startSocks(_:username:password:) throws` |
| `StopSocks()` | `stopSocks() throws` |
| `SetBandwidthLimit(up, down int64)` | `setBandwidthLimit(_:downBytesPerSec:)` |
| `SetGeoBypass(enabled)` | `setGeoBypass(_:)` |
| `SetBypassDomains(domains)` | `setBypassDomains(_:)` |
| `Stats()` | `stats() -> String` (JSON) |
| `Test()` | `test() -> String` (`""` = ok) |
| `Stop()` | `stop() throws` |

`Tunnel.Dial` is skipped by gobind (unsupported types) — the app does
not use it. The TUN data plane is the core's minimal pure-Go TCP/IP
stack (`core/tunstack.go`); there is no gVisor/netstack dependency
anywhere on the Swift side.

## The TUN file descriptor

`NEPacketTunnelProvider` has no public accessor for the utun fd, so
`PacketTunnelProvider` tries, in order:

1. **Direct fd** — the packet flow's private `socket` ivar, whose
   `fileDescriptor` ivar is the utun fd (the ivar names used by
   open-source packet-tunnel providers). Read with the Objective-C
   runtime, never KVC, so a renamed ivar yields `nil` instead of an
   exception; the fd is validated with `fcntl(fd, F_GETFD)`.
2. **Packet bridge** (fully public API) — a `SOCK_DGRAM` Unix
   socketpair; one end goes to `AttachTun`, packets are shuttled
   between the other end and `packetFlow`. `SOCK_DGRAM` preserves
   packet boundaries and the core only does plain `Read`/`Write` on
   the fd, so the socket end behaves exactly like a TUN fd to it.

The path used is written to the log. Network settings: `10.8.0.2/32`,
default route `0.0.0.0/0`, plus (VPN mode) `fd00::2/128` with
default route `::/0` so IPv6 cannot leak around the tunnel (the core
answers AAAA with no addresses and refuses IPv6 with a TCP RST / ICMPv6
unreachable so apps fall back to IPv4 at once), DNS `10.8.0.1` (all
domains), MTU 1500.

## iOS differences from Android (as agreed)

* **No per-app routing.** iOS per-app VPN is
  enterprise/MDM-only.
* **Protection.** *Always-on* is on-demand VPN
  (`NEOnDemandRuleConnect`, on for new installs); a user Disconnect
  turns on-demand off first so iOS does not reconnect at once. *Kill
  switch* (default on, VPN mode) sets `includeAllNetworks` +
  `excludeLocalNetworks`; when the tunnel fails the extension does not
  cancel: it keeps its routes up (traffic blocked), publishes stats
  state `blocked` (Home: "Traffic blocked until reconnected") and
  reconnects with backoff 5s/10s/20s/30s after automatic failover has
  had its turn. With the kill switch off a failure cancels the tunnel
  with an error, as before.
* **SOCKS is secondary.** In SOCKS mode the extension starts the core
  with no included routes and runs the SOCKS5 listener on
  `127.0.0.1:port`. iOS backgrounding limits what other apps can do
  with a loopback proxy, so VPN is the primary mode and the UI says so.
* Resolvers: Built-in, Custom (typed list) and Import (a .txt file
  picked with `.fileImporter`, cleaned and sorted by
  `ResolverFileImport.swift`, stored separately from Custom). Custom
  and Import both send only their own list, with no discovery.
* Everything else is the same: proxy
  settings, bandwidth limits, Iran geo bypass, the Fastest and Auto
  switch chips on the Servers screen (automatic server failover),
  auto-reconnect + health checks, live stats, config import/export,
  capped logs, Persian RTL + dark mode, Model B dashboard with the
  connected server's IP in the status card.

## Privacy rules baked in

* The app ships with **no pre-configured server** — no zone, key or IP
  is hardcoded anywhere (checked by `verify_ios.py`).
* The SOCKS password lives in the **Keychain** only. It is passed to
  the extension inside the VPN provider configuration at connect time
  and is **never** in UserDefaults, logs, or exported configs. The
  connection-sharing password is likewise Keychain-only (App Group
  access group, so the extension can read it); sharing requires a
  password by default, and the requirement can be turned off for a
  trusted network.
* A subscription is a URL only — there is no subscription password;
  the link itself is the credential (see `../PRIVACY.md`).
* The shared log is capped at **500 entries**; with diagnostic logs
  off (the default) only error entries are recorded.
* Config export is a `unbar://add?c=...` link (zone, key, resolvers)
  shown as a QR code or copyable text; import accepts a pasted link.

## iOS 14 notes

* Deployment target is **14.0** (iPhone 6s and later — the iOS 14
  device floor). The app uses `@ObservedObject`/`@EnvironmentObject`,
  Combine, completion handlers, `NavigationView`,
  `UIActivityIndicatorView`, and window `overrideUserInterfaceStyle`
  (via `connectedScenes`) for the manual light/dark setting. `.task`
  (iOS 15) and `NavigationStack` (iOS 16) are still avoided. Resolver
  import uses `.fileImporter` (iOS 14) with security-scoped access.
* Version: `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` are build
  settings set in `tools/generate_project.py` for all targets (1.1.2,
  build 139); the Info.plists read them.
* The app lifecycle is `UIApplicationDelegate` + `UISceneDelegate`
  with a `UIHostingController` (the delegate pattern, kept for the
  shared scene handling).
* In-app language (English/Persian) is implemented by loading the
  right `.lproj` bundle directly; RTL layout comes from the
  `layoutDirection` environment value.
* Dark app icons use the iOS 18+ `luminosity: dark` appearances in the
  app icon set; they are ignored on older iOS.
