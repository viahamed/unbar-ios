// PsiphonSection.swift — Psiphon inside Unbar (1.1.0), the iOS
// port of Android's PsiphonSection / PsiphonHomeRow /
// PsiphonCountrySelector / PsiphonRegionList (SettingsScreen.kt,
// HomeScreen.kt) and PsiphonStatus.kt.
//
// Traffic exits from another country through Psiphon, which itself
// connects only inside the Unbar tunnel. Default off; Auto
// (fastest) is the default exit; the country list auto-updates from
// the core's reported egress regions (usable servers only — a
// country with none stays hidden until it gets one, and a chosen
// country that disappears falls back to Auto in StatsStore).
// Turning it on, off, or changing country applies live: the setting
// is saved to the App Group snapshot, then PsiphonMessage.apply
// tells the extension to hand it to the running core.
//
// The strings live here in FA/EN pairs instead of Localizable.strings
// (this change's file scope is Swift only); they are Android's
// psiphon_* / tutorial strings verbatim, except the connecting line,
// which takes the colon form («در حال اتصال به سایفون: خودکار
// (سریع‌ترین)…») so the country never reads as a second parenthesis.

import SwiftUI

/// Android's psiphon_* strings, FA and EN.
enum PsiphonStrings {
    static func text(_ fa: String, _ en: String, _ loc: LocalizationManager) -> String {
        return loc.effectiveCode == "fa" ? fa : en
    }

    static func title(_ loc: LocalizationManager) -> String {
        text("سایفون", "Psiphon", loc)
    }
    static func subtitle(_ loc: LocalizationManager) -> String {
        text("خروجی از کشور دیگر، از داخل تونل آنبار.",
             "Exit from another country, inside the Unbar tunnel.", loc)
    }
    static func exitCountry(_ loc: LocalizationManager) -> String {
        text("کشور خروجی", "Exit country", loc)
    }
    static func auto(_ loc: LocalizationManager) -> String {
        text("خودکار (سریع‌ترین)", "Auto (fastest)", loc)
    }
    static func regionsEmpty(_ loc: LocalizationManager) -> String {
        text("لیست کشورها بعد از اولین اتصال با سایفون روشن می‌رسد.",
             "The country list arrives after the first connection with Psiphon on.", loc)
    }
    static func showOnHome(_ loc: LocalizationManager) -> String {
        text("نمایش در صفحهٔ اصلی", "Show on Home", loc)
    }
    static func connecting(_ label: String, _ loc: LocalizationManager) -> String {
        text("در حال اتصال به سایفون: \(label)…",
             "Connecting to Psiphon: \(label)…", loc)
    }
    static func connected(_ label: String, _ loc: LocalizationManager) -> String {
        text("به سایفون وصل است (\(label)).",
             "Connected to Psiphon (\(label)).", loc)
    }
    static func stopped(_ loc: LocalizationManager) -> String {
        text("سایفون هنوز وصل نشده است.", "Psiphon is not connected yet.", loc)
    }
    static func retrying(_ loc: LocalizationManager) -> String {
        text("سایفون هنوز وصل نشده — در حال تلاش دوباره…",
             "Psiphon couldn't connect yet — retrying…", loc)
    }
    static func failed(_ loc: LocalizationManager) -> String {
        text("اتصال سایفون ناموفق بود — همچنان در حال تلاش…",
             "Psiphon connection failed — still retrying…", loc)
    }
    static func unavailable(_ label: String, _ loc: LocalizationManager) -> String {
        text("فعلاً هیچ سرور سایفونِ در دسترسی در \(label) نیست — همچنان در حال تلاش. می‌توانید کشور دیگری انتخاب کنید.",
             "No reachable Psiphon servers in \(label) right now — still trying. You can choose another country.", loc)
    }
    /// Guide (Android tutorial_settings_psiphon / tutorial_home_psiphon).
    static func guideSettingsTitle(_ loc: LocalizationManager) -> String { title(loc) }
    static func guideSettingsBody(_ loc: LocalizationManager) -> String {
        text("با سایفون روشن، ترافیک از خودکار (سریع‌ترین) که پیش‌فرض است، یا کشوری که انتخاب می‌کنید بیرون می‌رود. لیست کشورها خودکار به‌روز می‌شود. کشوری که سرور قابل استفاده ندارد پنهان می‌ماند تا وقتی سرور بگیرد؛ اگر کشور انتخابی‌تان از لیست حذف شود، سایفون به خودکار برمی‌گردد. کارت صفحهٔ اصلی آن وقت آی‌پی و کشور خروجی سایفون را نشان می‌دهد. تا سایفون وصل نشود، ترافیک نگه داشته می‌شود و بدون آن بیرون نمی‌رود. خود سایفون فقط از داخل تونل آنبار وصل می‌شود، پس اپراتور همچنان فقط DNS می‌بیند. اتصال دیرتر برقرار می‌شود و سرعت می‌تواند کمتر شود. وقتی خاموش است، آنبار دقیقاً مثل قبل کار می‌کند. سایت‌های ایرانی با آن گزینهٔ روشن همچنان مستقیم باز می‌شوند. سوییچ و کشور در صفحهٔ اصلی هم هستند؛ با «نمایش در صفحهٔ اصلی» در تنظیمات پنهانشان کنید.",
             "With Psiphon on, traffic exits from Auto (fastest), the default, or the country you pick. The country list updates automatically. A country with no usable server is hidden until it gets one; if your chosen country disappears from the list, Psiphon returns to Auto. The Home card then shows Psiphon's exit IP and country. Until Psiphon connects, traffic is held and does not go out without it. Psiphon itself connects only inside the Unbar tunnel, so your operator still sees only DNS. Connecting takes longer and speed can drop. Off, Unbar works exactly as before. Iranian sites still open directly when that option is on. The switch and country also sit on Home; hide them with Show on Home in Settings.", loc)
    }
    static func guideHomeTitle(_ loc: LocalizationManager) -> String {
        text("سایفون در صفحهٔ اصلی", "Psiphon on Home", loc)
    }
    static func guideHomeBody(_ loc: LocalizationManager) -> String {
        text("ردیف سایفون پایین کارت اتصال است. سوییچ و کشورش دقیقاً مثل تنظیمات کار می‌کنند. هنگام اتصال سایفون، چرخان کوچکی جای فلش کنار کشور می‌آید. با «نمایش در صفحهٔ اصلی» در تنظیمات می‌توانید این ردیف را پنهان کنید.",
             "The Psiphon row sits at the bottom of the connection card. Its switch and country work exactly as in Settings. While Psiphon connects, a small spinner replaces the arrow beside the country. Hide the row with Show on Home in Settings.", loc)
    }
    /// About chips (Android about_chip_app_psiphon + the Soar chip):
    /// exactly these two, neutral, no repetition.
    static func aboutAppChip(version: String, _ loc: LocalizationManager) -> String {
        text("برنامه \(version) · سایفون · GPL-3.0",
             "App \(version) · Psiphon · GPL-3.0", loc)
    }
    static let aboutSoarChip = "Soar v0.2.6 · Apache-2.0"
}

/// Psiphon country name in the app language (Android
/// psiphonCountryName): FA names in Persian, EN names in English,
/// the ISO code itself when the locale has no name for it.
func psiphonCountryName(_ code: String, loc: LocalizationManager) -> String {
    let upper = code.uppercased()
    let name = Locale(identifier: loc.effectiveCode)
        .localizedString(forRegionCode: upper)
    if let name = name, !name.isEmpty, name.uppercased() != upper {
        return name
    }
    return upper
}

/// Android PsiphonStatusKind: CONNECTING covers the backoff between
/// attempts too; a stretch that already failed an attempt reads
/// RETRYING, a long one FAILED (the core keeps retrying either way).
/// UNAVAILABLE: the chosen country has no reachable server right now.
enum PsiphonStatusKind {
    case connected, connecting, retrying, unavailable, failed, stopped

    static func of(tunnelConnected: Bool, connected: Bool, running: Bool,
                   lastErr: String, pendingMs: Int64,
                   pendingAttempts: Int) -> PsiphonStatusKind {
        if !tunnelConnected { return .stopped }
        if connected { return .connected }
        if lastErr == "no_candidates" || lastErr == "unreachable" { return .unavailable }
        if pendingAttempts >= 5 || pendingMs >= 180_000 { return .failed }
        if pendingAttempts >= 2 || pendingMs >= 30_000
            || (!running && !lastErr.isEmpty) { return .retrying }
        return .connecting
    }
}

/// Applies a Psiphon change: save first (the extension re-reads the
/// snapshot), then tell the live extension. Disconnected, the next
/// connect reads the same snapshot / tunnel configuration.
func applyPsiphonChange(settings: AppSettings, vpn: VPNManager) {
    settings.save()
    if vpn.isConnected {
        vpn.sendNetTestMessage(PsiphonMessage.apply) { _ in }
    }
}

/// The country selector chip, one component for Settings and Home
/// (Android PsiphonCountrySelector): a soft neutral chip with the
/// country name and a chevron beside it, no coloured frame. Off:
/// paler chip, muted text, disabled. While connecting, a small
/// spinner takes the chevron's place so the row never grows.
struct PsiphonCountrySelector: View {
    var label: String
    var enabled: Bool
    var expanded: Bool = false
    var connecting: Bool = false
    @ObservedObject private var palette = Palette.shared

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            Text(label)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(enabled ? Color("Ink") : Color("Muted").opacity(0.55))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 170)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color("SurfaceVariant").opacity(enabled ? 1 : 0.6)))
            if connecting {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: palette.accent))
                    .scaleEffect(0.7)
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color("Muted").opacity(enabled ? 1 : 0.55))
                    .frame(width: 20, height: 20)
            }
        }
        .contentShape(Rectangle())
    }
}

/// The exit-country list, shared by Settings (expanded under the
/// switch) and Home (expanded under the row): Auto (fastest) first,
/// then every reported egress country, name + ISO tag in one aligned
/// end column. Selected Auto sits in a neutral chip, a manual
/// country in a filled accent chip, 8pt corners like every app chip,
/// name centred, chip sized to the name. No tick.
struct PsiphonRegionList: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var loc: LocalizationManager
    @ObservedObject private var palette = Palette.shared
    /// Called after a country is picked (Home collapses its list).
    var onPicked: (() -> Void)? = nil

    private var regions: [String] {
        cleanPsiphonRegions(settings.psiphonKnownRegions
            + [validPsiphonRegion(settings.psiphonRegion)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            regionRow(code: "", label: PsiphonStrings.auto(loc), iso: nil)
            Divider()
            if regions.isEmpty {
                Text(PsiphonStrings.regionsEmpty(loc))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            }
            ForEach(regions, id: \.self) { code in
                regionRow(code: code, label: psiphonCountryName(code, loc: loc), iso: code)
                if code != regions.last {
                    Divider()
                }
            }
        }
    }

    private func regionRow(code: String, label: String, iso: String?) -> some View {
        let selected = validPsiphonRegion(settings.psiphonRegion) == code
        return Button(action: {
            settings.psiphonRegion = code
            applyPsiphonChange(settings: settings, vpn: vpn)
            onPicked?()
        }) {
            HStack(alignment: .center, spacing: 8) {
                if selected {
                    Text(label)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(code.isEmpty ? Color("Ink") : palette.onAccent)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 190)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 4)
                        .frame(minHeight: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(code.isEmpty ? Color("SurfaceVariant") : palette.accent))
                    Spacer(minLength: 0)
                } else {
                    Text(label)
                        .font(.system(size: 15))
                        .foregroundColor(Color("Ink"))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let iso = iso {
                    // Fixed-width end column: every ISO tag sits at
                    // the same x, FA and EN.
                    Text(iso)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .frame(width: 40, alignment: .trailing)
                }
            }
            .frame(minHeight: 44)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleOnPressStyle())
        .accessibility(label: Text(label))
        .accessibility(addTraits: selected ? [.isSelected] : [])
    }
}

/// The honest status line under the Settings switch, shown whenever
/// Psiphon is on — also while the tunnel itself is disconnected, so
/// the switch never looks like it does nothing. The connected line
/// names the real exit country, but only when it matches the chosen
/// region (or Auto): a leftover country from the previous selection
/// must not read as the current exit.
struct PsiphonStatusLine: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var stats: StatsStore
    @EnvironmentObject var loc: LocalizationManager

    var body: some View {
        Text(statusText)
            .font(.footnote)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func regionLabel(_ code: String) -> String {
        code.isEmpty ? PsiphonStrings.auto(loc) : psiphonCountryName(code, loc: loc)
    }

    private var statusText: String {
        let region = validPsiphonRegion(settings.psiphonRegion)
        switch PsiphonStatusKind.of(
            tunnelConnected: vpn.isConnected,
            connected: stats.psiphonConnected,
            running: stats.psiphonRunning,
            lastErr: stats.psiphonLastErr,
            pendingMs: stats.psiphonPendingMs,
            pendingAttempts: stats.psiphonPendingAttempts) {
        case .connected:
            let exit = stats.psiphonExitCountry
            let label = (!exit.isEmpty && (region.isEmpty || exit == region))
                ? psiphonCountryName(exit, loc: loc)
                : regionLabel(region)
            return PsiphonStrings.connected(label, loc)
        case .connecting:
            return PsiphonStrings.connecting(regionLabel(region), loc)
        case .retrying:
            return PsiphonStrings.retrying(loc)
        case .unavailable:
            return PsiphonStrings.unavailable(regionLabel(region), loc)
        case .failed:
            return PsiphonStrings.failed(loc)
        case .stopped:
            return PsiphonStrings.stopped(loc)
        }
    }
}

/// Psiphon in Settings (Android PsiphonSection): its own section
/// after Resolvers, before Routing. Switch default off, main
/// colour like every switch. On: the status line and a collapsible
/// exit-country row (collapsed, the selected country in a soft
/// chip; expanded, the country list). Off: no list, Psiphon does
/// not run at all. Show on Home (default on) hides the Home row
/// without touching Psiphon itself.
struct PsiphonSettingsSection: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var loc: LocalizationManager
    @State private var expanded = false

    var body: some View {
        Section(header: Text(PsiphonStrings.title(loc))) {
            TCPModeSwitchRow(label: PsiphonStrings.title(loc),
                             subtitle: PsiphonStrings.subtitle(loc),
                             isOn: enabledBinding)
            if settings.psiphonEnabled {
                PsiphonStatusLine()
                Button(action: { expanded.toggle() }) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(PsiphonStrings.exitCountry(loc))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Color("Ink"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        PsiphonCountrySelector(label: regionLabel,
                                               enabled: true,
                                               expanded: expanded)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScaleOnPressStyle())
                .accessibility(label: Text(
                    "\(PsiphonStrings.exitCountry(loc)): \(regionLabel)"))
                if expanded {
                    PsiphonRegionList()
                }
            }
            TCPModeSwitchRow(label: PsiphonStrings.showOnHome(loc),
                             isOn: $settings.psiphonShowOnHome)
        }
        .onChange(of: settings.psiphonEnabled) { enabled in
            // Turning Psiphon off collapses the country list:
            // turning it back on starts collapsed.
            if !enabled { expanded = false }
        }
    }

    private var regionLabel: String {
        let region = validPsiphonRegion(settings.psiphonRegion)
        return region.isEmpty ? PsiphonStrings.auto(loc)
            : psiphonCountryName(region, loc: loc)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { settings.psiphonEnabled },
                set: { value in
                    settings.psiphonEnabled = value
                    applyPsiphonChange(settings: settings, vpn: vpn)
                })
    }
}

/// Psiphon on Home (Android model 2, compact): one 44pt-minimum row
/// inside the connection card, under a divider, no background
/// strip. One side «سایفون»/Psiphon + the main-colour switch,
/// opposite the neutral country chip; off = grey and disabled.
/// While Psiphon connects, a small spinner replaces the chevron.
/// Tapping the chip expands the country list under the row (iOS has
/// no anchored dropdown with this row layout). Hidden completely
/// when Show on Home is off in Settings.
struct PsiphonHomeRow: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vpn: VPNManager
    @EnvironmentObject var stats: StatsStore
    @EnvironmentObject var loc: LocalizationManager
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(PsiphonStrings.title(loc))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color("Ink"))
                    .lineLimit(1)
                    .accessibility(hidden: true)
                TCPModeSwitch(isOn: enabledBinding)
                    .accessibility(label: Text(PsiphonStrings.title(loc)))
                Spacer(minLength: 0)
                Button(action: { expanded.toggle() }) {
                    PsiphonCountrySelector(label: regionLabel,
                                           enabled: settings.psiphonEnabled,
                                           expanded: expanded,
                                           connecting: connecting)
                        .frame(minHeight: 44)
                }
                .buttonStyle(ScaleOnPressStyle())
                .disabled(!settings.psiphonEnabled)
                .accessibility(label: Text(
                    "\(PsiphonStrings.exitCountry(loc)): \(regionLabel)"))
            }
            .frame(minHeight: 44)
            if expanded && settings.psiphonEnabled {
                PsiphonRegionList(onPicked: { expanded = false })
                    .padding(.bottom, 6)
            }
        }
        .onChange(of: settings.psiphonEnabled) { enabled in
            if !enabled { expanded = false }
        }
    }

    /// The spinner spins the whole pending stretch: tunnel up,
    /// Psiphon on, not yet connected.
    private var connecting: Bool {
        settings.psiphonEnabled && vpn.isConnected && !stats.psiphonConnected
    }

    private var regionLabel: String {
        let region = validPsiphonRegion(settings.psiphonRegion)
        return region.isEmpty ? PsiphonStrings.auto(loc)
            : psiphonCountryName(region, loc: loc)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { settings.psiphonEnabled },
                set: { value in
                    settings.psiphonEnabled = value
                    applyPsiphonChange(settings: settings, vpn: vpn)
                })
    }
}
