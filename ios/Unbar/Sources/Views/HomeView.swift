// HomeView.swift — the Model B dashboard.
// A big status card ("You are not protected" / "You are protected" plus the connected server's IP), live stat cards (speed, latency, data usage), the active server, and the status-card footer that connects/disconnects.

import SwiftUI

struct HomeView: View {
    @ObservedObject var palette = Palette.shared
    var splashLogoNamespace: Namespace.ID? = nil
    var headerLogoVisible: Bool = true
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var stats: StatsStore
    @EnvironmentObject var loc: LocalizationManager
    @EnvironmentObject var router: TabRouter
    @Environment(\.colorScheme) private var colorScheme

@State var showError = false
@State var errorKey = ""
@State var showLogs = false
/// The status-card mode switch is held down.
@State var modeSwitchPressed = false

init(splashLogoNamespace: Namespace.ID? = nil,
                headerLogoVisible: Bool = true) {
        self.splashLogoNamespace = splashLogoNamespace
        self.headerLogoVisible = headerLogoVisible
    }

var body: some View {
    NavigationView {
        ScrollView {
            // Android's Home:
            // Guide, the status card, the no-server card (only with no
            // server), the stats grid. The logo lockup sits in the top
            // bar (no "Home" title, no server row: the status card shows
            // the server). 14pt between items, 16 x 14 page padding.
            VStack(spacing: 14) {
                tutorialSection
                statusCard
                // (Android failover_switched, shown there in the
                // connection notification) iOS cannot change the Live
                // Activity from the tunnel, so the notice also shows
                // here for ~10 s after an automatic server switch.
                if let switched = stats.failoverSwitchedTo, vpn.isConnected {
                    Text(loc.tr("home.failover_switched", switched))
                        .font(.footnote)
                        .foregroundColor(Palette.shared.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
                if settings.servers.isEmpty {
                    noServerCard
                }
                statsGrid
                if vpn.state == .connected && settings.connectionMode == .socks {
                    NoteText(loc.tr("home.socks_note"))
                }
                Spacer().frame(height: 68)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        // Page background.
        .background(Color("AppBackground"))
        //: the Home content keeps the locale direction
        // (RTL in Persian); the nav bar itself is forced LTR by the
        // NavigationView environment below, so the title stays left
        // and the moon toggle stays right.
        .environment(\.layoutDirection, loc.isRTL ? .rightToLeft : .leftToRight)
        // The logo lockup
        // is the bar's title on Home; logs (only with Diagnostic logs
        // on) and the theme toggle on the end side, 8pt in from the edge.
        .navigationBarTitle("", displayMode: .inline)
        .navigationBarItems(leading: brandHeader, trailing: topBarButtons)
        // Hidden link driven by the debug shortcut button.
        .background(
            NavigationLink(destination: LogsView().environmentObject(loc), isActive: $showLogs) {
                EmptyView()
            }
        )
    }
    //: the Home top bar (nav title + moon toggle) stays LTR
    // in every language — in Persian the bar must not mirror.
    .environment(\.layoutDirection, .leftToRight)
    .onAppear {
        // (Android homeVisible) The live latency re-pings only while
        // Home is on screen.
        stats.homeVisible = true
        if vpn.isConnected {
            stats.startPolling()
            vpn.maybeBackgroundRescan()
        }
    }
    .onDisappear {
        stats.homeVisible = false
    }
    .onReceive(NotificationCenter.default.publisher(
        for: UIApplication.willEnterForegroundNotification)) { _ in
        //: foreground while connected is a
        // background re-scan trigger — a thin/stale pool refreshes
        // silently. maybeBackgroundRescan itself guards on
        // connected, Built-in, pool state, and once-a-day.
        if vpn.isConnected {
            vpn.maybeBackgroundRescan()
        }
    }
    .onReceive(vpn.$state) { state in
        if state == .connected {
            stats.startPolling()
            vpn.maybeBackgroundRescan()
            if let server = settings.activeServer {
                ConnectionHistoryStore.shared.sessionStarted(
                    serverName: server.name, serverZone: server.zone,
                    upBytes: stats.upBytes, downBytes: stats.downBytes)
            }
        } else if state == .disconnected {
            stats.stopPolling()
            ConnectionHistoryStore.shared.sessionEnded(
                upBytes: stats.upBytes, downBytes: stats.downBytes)
        }
    }
    .unbarDialog(isPresented: $showError,
                 title: loc.tr("common.error"),
                 message: loc.tr(errorKey),
                 warning: true,
                 primaryTitle: loc.tr("common.ok"),
                 primaryAction: {})
}

// MARK: - Top bar buttons

/// Debug shortcut next to the theme toggle: opens the
/// logs screen. The theme toggle stays at the far edge.
var topBarButtons: some View {
    HStack(spacing: 4) {
        // Only while Diagnostic logs
        // is on.
        if settings.diagnosticLogs {
            Button(action: { showLogs = true }) {
                Image(systemName: "ladybug.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Palette.shared.main)
                    .frame(width: 40, height: 40, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ScaleOnPressStyle(pressedScale: 0.85))
            .accessibility(label: Text(loc.tr("settings.logs")))
        }
        themeToggleButton
        // the theme toggle sits a little in from the edge.
        Spacer().frame(width: 8)
    }
}

// MARK: - Theme toggle

var isDarkMode: Bool {
    switch settings.appearance {
    case .dark:
        return true
    case .light, .highContrast:
        return false
    case .system:
        return colorScheme == .dark
    }
}

var themeToggleButton: some View {
    Button(action: {
        let next: AppearanceChoice = isDarkMode ? .light : .dark
        settings.appearance = next
        ThemeManager.shared.appearance = next
    }) {
        Image(systemName: isDarkMode ? "sun.max.fill" : "moon.fill")
            .font(.system(size: 18, weight: .medium))
            .foregroundColor(Palette.shared.main)
            .frame(width: 40, height: 40, alignment: .center)
            .contentShape(Rectangle())
    }
    .buttonStyle(ScaleOnPressStyle(pressedScale: 0.85))
    .accessibility(label: Text(loc.tr(isDarkMode ? "home.cd_theme_to_light" : "home.cd_theme_to_dark")))
}

// MARK: - Brand header + status card

/// The approved Unbar logo lockup — wordmark with "by Break
/// The Barriers" under it — the same "Logo" image as Splash and About
/// (light/dark variants in the asset). viahamed chose this (option B,
/// 2026-12-02) over the tagline beside a text title.
@ViewBuilder
var brandHeader: some View {
    // In the top bar like Android (UnbarLogo with
    // the tagline): the lockup's height fits the 44pt inline bar.
    // During the splash transition the header logo is a same-size
    // placeholder; the splash logo lands exactly here via matched
    // geometry, so the lockup is never drawn twice.
    if headerLogoVisible {
        // Two-layer logo following the palette; the splash and
        // About keep the fixed brand artwork.
        let logo = UnbarLogoView()
            .frame(height: 38)
        if let splashLogoNamespace {
            logo.matchedGeometryEffect(id: "splashLogo",
                                       in: splashLogoNamespace)
        } else {
            logo
        }
    } else {
        Color.clear
            .frame(width: 38 * 2.32, height: 38)
            .accessibility(hidden: true)
    }
}

// MARK: - Home tutorial 
//
// The 16 Home topics, in one ungrouped section like the Servers
// tutorial. Text via loc.tr — keys tutorial.home.<topic>.title/body.

var tutorialSection: some View {
    TutorialAccordion(titleKey: "guide.title", sections: [TutorialSection(topics: homeTutorialTopics)], asCard: true)
}

var homeTutorialTopics: [TutorialTopic] {
    [
        // First-time overview.
        TutorialTopic(titleKey: "tutorial.home.start.title",
                      bodyKey: "tutorial.home.start.body"),
        // DNS-tunnel detectability: content is hidden, use is not.
        TutorialTopic(titleKey: "tutorial.home.detectability.title",
                      bodyKey: "tutorial.home.detectability.body"),
        TutorialTopic(titleKey: "tutorial.home.menu.title",
                      bodyKey: "tutorial.home.menu.body"),
        TutorialTopic(titleKey: "tutorial.home.status.title",
                      bodyKey: "tutorial.home.status.body"),
        // Kill switch notice: blocked / not protected.
        TutorialTopic(titleKey: "tutorial.home.blocked.title",
                      bodyKey: "tutorial.home.blocked.body"),
        TutorialTopic(titleKey: "tutorial.home.server.title",
                      bodyKey: "tutorial.home.server.body"),
        TutorialTopic(titleKey: "tutorial.home.mode.title",
                      bodyKey: "tutorial.home.mode.body"),
        // Psiphon on Home (1.1.0).
        TutorialTopic(literalTitle: PsiphonStrings.guideHomeTitle(loc),
                      literalBody: PsiphonStrings.guideHomeBody(loc)),
        TutorialTopic(titleKey: "tutorial.home.download.title",
                      bodyKey: "tutorial.home.download.body"),
        TutorialTopic(titleKey: "tutorial.home.latency.title",
                      bodyKey: "tutorial.home.latency.body"),
        TutorialTopic(titleKey: "tutorial.home.quality.title",
                      bodyKey: "tutorial.home.quality.body"),
        TutorialTopic(titleKey: "tutorial.home.active.title",
                      bodyKey: "tutorial.home.active.body"),
        TutorialTopic(titleKey: "tutorial.home.scan.title",
                      bodyKey: "tutorial.home.scan.body"),
        TutorialTopic(titleKey: "tutorial.home.today.title",
                      bodyKey: "tutorial.home.today.body"),
        TutorialTopic(titleKey: "tutorial.home.session.title",
                      bodyKey: "tutorial.home.session.body"),
        TutorialTopic(titleKey: "tutorial.home.time.title",
                      bodyKey: "tutorial.home.time.body"),
        TutorialTopic(titleKey: "tutorial.home.streams.title",
                      bodyKey: "tutorial.home.streams.body"),
    ]
}

/// The tunnel is up but the extension's kill switch is
/// holding traffic while it reconnects (stats state "blocked").
var trafficBlocked: Bool {
    vpn.isConnected && stats.tunnelState == "blocked"
}

/// The VPN went off after an error with the kill switch
/// off: traffic is going direct.
var unprotectedAfterError: Bool {
    vpn.state == .disconnected && vpn.lastError != nil && !settings.killSwitch
}

/// Status tag, v4: shaped like the VPN mode key below —
/// a rounded rect (8pt corners), NOT a capsule — with solid brand
/// colours and white text (see DisplayStatus.pillColors). ~23pt tall
/// (12pt, 3x9 padding). Reads the single display-state source
/// (StatsStore.displayStatus) — never derived here.
var statusPill: some View {
    // Protected = main, attention/proxy = accent, grey keeps the
    // neutral tokens from DisplayStatus.
    let grey = stats.displayStatus.pillColors(isDark: isDarkMode)
    let bg: Color
    let text: Color
    switch stats.displayStatus.tone {
    case .blue:
        bg = palette.main
        text = palette.onMain
    case .orange:
        bg = palette.accent
        text = palette.onAccent
    case .grey:
        bg = grey.bg
        text = grey.text
    }
    return Text(loc.tr(stats.displayStatus.labelKey))
        .font(.system(size: 12, weight: .semibold))
        .foregroundColor(text)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8).fill(bg))
}

/// The status card
/// stays on the surface colour in every state — the state is the
/// Connect / Disconnect word in the footer, not a coloured card. It
/// shows the server name on its own line, then (connected) the IP in
/// monospace with the country as a small two-letter pill (no flags
/// anywhere in the app). A failed connect tints the card pale orange
/// (orange 14% over the surface). The footer holds Connect /
/// Disconnect (orange) on the start side and the VPN / Proxy switch on
/// the end side. Every colour is read straight from the theme, so a
/// light/dark switch repaints the card, the footer and the switch on
/// the same frame as the rest of the app; only the error tint and the
/// switch fill animate their strength.
var statusCard: some View {
    let blocked = trafficBlocked
    let connected = vpn.isConnected && !blocked
    let busy = vpn.isTransitioning
    let failed = vpn.state == .disconnected && vpn.lastError != nil
    let unprotected = unprotectedAfterError
    return VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                if let server = settings.activeServer {
                    // The tag sits on the PHYSICAL
                    // right in both languages, in the SAME row as the
                    // server name: after the name in LTR, before the
                    // name in RTL. An HStack lays its children out in
                    // layout-direction order, so the tag is placed
                    // before the name when the app is RTL (loc.isRTL
                    // is what the root layout direction is set from)
                    // and after it otherwise. The name truncates so a
                    // long name can never push the tag off the card;
                    // the tag is ~23pt tall (12pt, 3x9 padding), the
                    // same height as the name line, so the card size
                    // does not change. The country pill below stays
                    // as is.
                    HStack(alignment: .center, spacing: 8) {
                        if loc.isRTL {
                            statusPill
                        }
                        Text(server.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color("Ink"))
                            .lineLimit(1)
                            // The name MUST expand to fill the row
                            // (maxWidth.infinity): that is what pushes
                            // the tag to the far right edge. Without it
                            // the tag sits glued to the name ( bug).
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !loc.isRTL {
                            statusPill
                        }
                    }
                    // Display-only: the live IP wins;
                    // while Go has not resolved it yet, show this
                    // server's last-known IP instead of a blank row —
                    // the Android home card's connectedServerIp, which
                    // is seeded from ServerEntity.lastServerIp at
                    // connect and replaced by the live value after.
                    // Psiphon exit IP + country only while the
                    // setting is on AND Psiphon is connected: while
                    // it connects, no IP shows (the server IP is not
                    // the exit). No Psiphon tag beside the IP: the
                    // Psiphon row in this card says it.
                    let psiphonOn = settings.psiphonEnabled && stats.psiphonConnected
                    let displayIP = psiphonOn ? stats.psiphonExitIP
                        : settings.psiphonEnabled ? ""
                        : stats.serverIP.isEmpty
                            ? (server.lastServerIp ?? "") : stats.serverIP
                    let displayCountry = psiphonOn ? stats.psiphonExitCountry
                        : settings.psiphonEnabled ? "" : stats.serverCountry
                    if connected && !displayIP.isEmpty {
                        HStack(alignment: .center, spacing: 8) {
                            // IP stays left-to-right in Persian too.
                            Text(displayIP)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(Color("Muted"))
                                .lineLimit(1)
                                .environment(\.layoutDirection, .leftToRight)
                            if displayCountry.count == 2 {
                                Text(displayCountry.uppercased())
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Color("Muted"))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color("SurfaceVariant")))
                            }
                        }
                    }
                } else {
                    Text(loc.tr("home.no_server"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color("Ink"))
                }
            }
            // Kill switch hold: a steady orange line (never
            // red/green) while traffic is blocked and the extension
            // retries. Radius 10 = hero 30 - 20 card padding.
            if blocked {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 16))
                        Text(loc.tr("home.traffic_blocked"))
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(Palette.shared.accent)
                    Text(loc.tr("home.traffic_blocked_hint"))
                        .font(.system(size: 12))
                        .foregroundColor(Color("Muted"))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.shared.accent.opacity(0.14))
                )
            }
            // A failed connect: the error in orange under the server
            // (with the kill switch off, first say traffic is going
            // outside the tunnel).
            if failed, let error = vpn.lastError {
                VStack(alignment: .leading, spacing: 2) {
                    if unprotected {
                        Text(loc.tr("home.traffic_unprotected"))
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(error)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(Palette.shared.accent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        Rectangle()
            .fill(Color("SurfaceVariant"))
            .frame(height: 1)
            .padding(.top, 10)
        HStack(alignment: .center) {
            Button(action: toggleConnection) {
                HStack(alignment: .center, spacing: 10) {
                    if busy {
                        ActivityIndicator(color: failed ? UIColor(named: "Ink") : Palette.shared.uiAccent)
                            .frame(width: 20, height: 20)
                        Text(vpn.state == .disconnecting ? loc.tr("home.disconnecting") : loc.tr("home.connecting"))
                    } else {
                        Image(systemName: "power")
                            .font(.system(size: 20, weight: .medium))
                        // Blocked is still a live session: the footer
                        // disconnects it.
                        Text(vpn.isConnected ? loc.tr("home.disconnect") : loc.tr("home.connect"))
                    }
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(failed ? Color("Ink") : Palette.shared.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(ScaleOnPressStyle())
            .disabled(settings.activeServer == nil && !vpn.isConnected && !busy)
            Spacer(minLength: 12)
            modeSwitch
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        // Psiphon row (1.1.0, model 2 compact): bottom of the
        // connection card, under a divider, no background strip.
        // Hidden completely when Show on Home is off in Settings.
        if settings.psiphonShowOnHome {
            Rectangle()
                .fill(Color("SurfaceVariant"))
                .frame(height: 1)
                .padding(.horizontal, 20)
            PsiphonHomeRow()
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
        }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
        ZStack {
            Color("Surface")
            Palette.shared.accent.opacity(0.14)
                .opacity(failed ? 1 : 0)
                .animation(.easeInOut(duration: 0.3), value: failed)
        }
    )
    .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.hero, style: .continuous))
}

/// (1.0.5- iOS, ports Android's status-card mode switcher,
/// 1.0.52 + ): a compact VPN | Proxy segmented
/// switch in the footer. The active segment is filled blue (VPN) or
/// orange (Proxy); the inactive one is plain text in the muted colour
/// in every state (: it stays dark while connected) and is the
/// tap target. While connected the tap reconnects in the new mode;
/// while disconnected it only stores the mode for the next connect.
/// The whole switch — track and both segments — springs to 0.9 on
/// press (). Only the fill's strength animates (200 ms), so a
/// light/dark switch repaints it at once. Radius 10 (8 + 2 inset).
var modeSwitch: some View {
    HStack(spacing: 0) {
        modeSegment(label: loc.tr("home.mode_vpn"), mode: .vpn, role: .main)
        modeSegment(label: loc.tr("home.mode_proxy"), mode: .socks, role: .accent)
    }
    .padding(2)
    .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color("SurfaceVariant"))
    )
    .scaleEffect(modeSwitchPressed ? 0.9 : 1)
    .animation(.spring(response: 0.18, dampingFraction: 0.8), value: modeSwitchPressed)
    // The segments are Latin labels in a fixed order (VPN first).
    .environment(\.layoutDirection, .leftToRight)
}

func modeSegment(label: String, mode: ConnectionMode, role: PaletteRole) -> some View {
    let active = settings.connectionMode == mode
    let activeColor = palette.color(role)
    // Pure white or black on the fill, by luminance.
    let activeText = palette.onColor(role)
    return Button(action: {
        // The active segment is not a target: tapping it does nothing.
        guard !active else { return }
        vpn.switchMode(mode)
    }) {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .foregroundColor(active ? activeText : Color("Muted"))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(activeColor)
                    .opacity(active ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: active)
            )
            .contentShape(Rectangle())
    }
    .buttonStyle(PressReportingStyle(pressed: $modeSwitchPressed))
}


}

/// Reports a button's pressed state into a
/// binding, so a group of buttons (the mode switch) can spring as one.
private struct PressReportingStyle: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { isPressed in
                pressed = isPressed
            }
    }
}

