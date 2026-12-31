// Components.swift — small reusable pieces for the Model B dashboard.

import SwiftUI

/// Nested corner radius rule, app-wide (mirrors Android
/// ui/theme/Theme.kt): inner radius = outer radius - padding.
/// Top-level cards are 24pt with 16pt padding, so panels, list boxes,
/// text fields and inner cards inside them are 8pt. The capsule menu
/// is 16pt with a 5pt inset, so its selected pill is 11pt. Fully
/// round pills and badges that do not hug a container corner keep
/// their own shape.
enum UnbarRadius {
    /// Top-level cards (Home stat cards, server / subscription cards,
    /// About rows, the Add button).
    static let outer: CGFloat = 24
    /// Panels, list boxes, text fields and inner cards inside a
    /// top-level card (24 - 16 padding).
    static let inner: CGFloat = 8
    /// The Home status (hero) card, 30 like Android's: its VPN/Proxy
    /// switch (radius 10) sits 20 from the corner.
    static let hero: CGFloat = 30
    /// Floating capsule menu and its selected pill (16 - 5 inset).
    static let capsule: CGFloat = 16
    static let capsulePill: CGFloat = 11
    /// Standard padding inside a top-level card.
    static let cardPadding: CGFloat = 16
}


/// Splits a Home stat
/// value into its number and unit: "1.2 KB/s" -> ("1.2", "KB/s"),
/// "412 ms" -> ("412", "ms"), "39/128" -> ("39", "/128"). A value with
/// no unit ("01:42:07", "—", a count) comes back whole.
func splitStatValue(_ raw: String) -> (number: String, unit: String) {
    let v = raw.replacingOccurrences(of: "\u{200E}", with: "").trimmingCharacters(in: .whitespaces)
    if let space = v.lastIndex(of: " "), space > v.startIndex {
        return (String(v[..<space]), String(v[v.index(after: space)...]))
    }
    if let slash = v.firstIndex(of: "/"), slash > v.startIndex,
       v[..<slash].allSatisfy({ $0.isNumber }) {
        return (String(v[..<slash]), String(v[slash...]))
    }
    return (v, "")
}

/// Shared fixed height for every Home stat card — the simple
/// cards' natural height — so all rows stay even. The richer
/// Quality and Test cards tighten their inner spacing to fit it.
let statCardHeight: CGFloat = 78

/// One live-stat card (speed up/down, latency, data usage).
/// `icon` is an SF Symbol name; `customIcon` is a two-tone custom
/// icon (StatIcons.swift) — when set it replaces the SF Symbol.
struct StatCard: View {
    @ObservedObject private var palette = Palette.shared
    var title: String
    var value: String
    var icon: String
    var customIcon: StatIconKind?

    init(title: String, value: String, icon: String) {
        self.title = title
        self.value = value
        self.icon = icon
        self.customIcon = nil
    }

    init(title: String, value: String, customIcon: StatIconKind) {
        self.title = title
        self.value = value
        self.icon = ""
        self.customIcon = customIcon
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                if let customIcon = customIcon {
                    StatIconView(kind: customIcon, size: 14)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 14))
                        .foregroundColor(Palette.shared.main)
                }
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            // Style B: the number
            // large and bold, its unit small and grey beside it, so the
            // eye lands on the value. LRM keeps "12 ms" in that order
            // in Persian.
            statValueText
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: statCardHeight)
        .background(Color("Surface"))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
        .hcOutline(cornerRadius: UnbarRadius.outer)
        // VoiceOver: one element, "Download, 1.2 kilobytes per
        // second" (Android: clearAndSetSemantics with spokenValue).
        .accessibilityElement(children: .ignore)
        .accessibility(label: Text(title))
        .accessibility(value: Text(A11y.spokenValue(value)))
    }
}

extension StatCard {
    fileprivate var statValueText: Text {
        let parts = splitStatValue(value)
        let number = Text("\u{200E}" + parts.number)
            .font(.system(size: 22, weight: .bold))
        guard !parts.unit.isEmpty else { return number }
        return number + Text(" " + parts.unit)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Color("Muted").opacity(0.7))
    }
}

/// A labelled row used in forms where a plain Text label is not enough.
struct NoteText: View {
    var text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The app's switch (1.0.5- iOS, ports Android's UnbarSwitch,
/// "switch model 2 blue", ): a 46x28 pill, a FIXED 21pt
/// white thumb in both states (it never shrinks), inset 2pt, sliding
/// on a stiff no-bounce spring. ON = brand-blue track and border; OFF
/// = neutral grey track (#E3E7EA) with a grey border (#C9D2DA), grey by
/// design — in the dark theme the dark greys #2B3646 / #465469, so an
/// OFF switch never looks white on the dark surface. Only the on/off
/// change animates: a light/dark switch repaints on the same frame
/// as the rest of the app. The whole switch springs to 0.95 on press.
/// Used for every switch in the app — never the system Toggle.
struct TCPModeSwitch: View {
    @Binding var isOn: Bool
    /// Every switch is main colour (Android colour matrix,
    /// 2026-12-28: ALL switches main, Psiphon included).
    var role: PaletteRole = .main
    @ObservedObject private var palette = Palette.shared
    @Environment(\.colorScheme) private var colorScheme

    /// What VoiceOver calls the switch (the setting it changes).
    var accessibilityName: String?

    init(isOn: Binding<Bool>, role: PaletteRole = .main,
         accessibilityName: String? = nil) {
        self._isOn = isOn
        self.role = role
        self.accessibilityName = accessibilityName
    }

    private static let offTrack = Color(red: 0xE3 / 255, green: 0xE7 / 255, blue: 0xEA / 255)
    private static let offBorder = Color(red: 0xC9 / 255, green: 0xD2 / 255, blue: 0xDA / 255)
    private static let offTrackDark = Color(red: 0x2B / 255, green: 0x36 / 255, blue: 0x46 / 255)
    private static let offBorderDark = Color(red: 0x46 / 255, green: 0x54 / 255, blue: 0x69 / 255)
    private static let offTrackHc = Color(red: 0x76 / 255, green: 0x76 / 255, blue: 0x76 / 255)

    var body: some View {
        let dark = colorScheme == .dark
        // High contrast: grey off track (4.5:1 against the white card
        // and thumb) with a black border (Android UnbarSwitchOff*Hc).
        let hc = palette.highContrast
        let track = isOn ? palette.color(role)
            : (hc ? Self.offTrackHc : (dark ? Self.offTrackDark : Self.offTrack))
        let border = isOn ? palette.color(role)
            : (hc ? Color.black : (dark ? Self.offBorderDark : Self.offBorder))
        return Button(action: { isOn.toggle() }) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                    .overlay(Capsule().strokeBorder(border, lineWidth: 1.5))
                    .animation(.easeInOut(duration: 0.2), value: isOn)
                Circle()
                    .fill(Color.white)
                    .frame(width: 21, height: 21)
                    .shadow(color: Color.black.opacity(0.18), radius: 1, x: 0, y: 1)
                    // Off at x = 2, on at 46 - 2 - 21 = 23.
                    .offset(x: isOn ? 23 : 2)
                    .animation(.spring(response: 0.16, dampingFraction: 1), value: isOn)
            }
            .frame(width: 46, height: 28)
            // LTR geometry in Persian too: on is always knob-right,
            // like the system switch.
            .environment(\.layoutDirection, .leftToRight)
        }
        .buttonStyle(ScaleOnPressStyle())
        // VoiceOver: named by its row (or the caller), state as the
        // value in the app language (was a fixed English "On"/"Off"
        // label).
        .accessibility(label: Text(accessibilityName ?? LocalizationManager.shared.tr("a11y.switch")))
        .accessibility(value: Text(A11y.onOff(isOn)))
    }
}

///: the
/// pressed element shrinks and springs back — no colour change, no
/// dimming. 0.95 by default; small controls use a smaller scale.
struct ScaleOnPressStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.95
    /// Keep the accent tint a default (or
    /// borderless) button gives its label, for text buttons in Form
    /// rows that now scale instead of flashing the row (Android's
    /// no-ripple PlainClickable + pressScale).
    var tinted: Bool = false

    init(pressedScale: CGFloat = 0.95, tinted: Bool = false) {
        self.pressedScale = pressedScale
        self.tinted = tinted
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(tinted ? Palette.shared.accent : nil)
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// A full settings row: label on the left, the app's switch on the
/// right. The switch itself carries the state; the row never uses the
/// system Toggle.
struct TCPModeSwitchRow: View {
    var label: String
    /// Optional one-line explanation under the label (Android
    /// SwitchRow's subtitle), muted and small.
    var subtitle: String?
    var role: PaletteRole = .main
    @Binding var isOn: Bool

    init(label: String, subtitle: String? = nil, role: PaletteRole = .main,
                isOn: Binding<Bool>) {
        self.label = label
        self.subtitle = subtitle
        self.role = role
        self._isOn = isOn
    }

    var body: some View {
        HStack(alignment: .center) {
            if let subtitle = subtitle {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(label)
            }
            Spacer()
            TCPModeSwitch(isOn: $isOn, role: role, accessibilityName: label)
        }
    }
}

// MARK: - Android Button / OutlinedButton 

/// Approved compact filled button: content-fit width,
/// 32pt visual height, 13pt semibold, 10pt horizontal padding,
/// 16pt radius, centred in a 48pt touch target. Wrap in a
/// Button with ScaleOnPressStyle.
struct FilledPillLabel: View {
    var title: String
    var role: PaletteRole = .main
    @ObservedObject private var palette = Palette.shared
    init(_ title: String, role: PaletteRole = .main) {
        self.title = title
        self.role = role
    }
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundColor(palette.onColor(role))
            .padding(.horizontal, 10)
            .frame(height: 32, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.color(role)))
            .frame(height: 48, alignment: .center)
            .contentShape(Rectangle())
    }
}

/// Approved compact outlined button: same metrics as
/// FilledPillLabel, brand-blue outline and text.
struct OutlinedPillLabel: View {
    var title: String
    var systemImage: String?
    var role: PaletteRole = .main
    @ObservedObject private var palette = Palette.shared
    init(_ title: String, systemImage: String? = nil, role: PaletteRole = .main) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
    }
    var body: some View {
        HStack(spacing: 4) {
            if let name = systemImage {
                Image(systemName: name)
                    .font(.system(size: 13, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(palette.color(role))
        .padding(.horizontal, 10)
        .frame(height: 32, alignment: .center)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(palette.color(role), lineWidth: 1))
        .frame(height: 48, alignment: .center)
        .contentShape(Rectangle())
    }
}

// MARK: - Share sheet (Android Intent.ACTION_SEND chooser)

/// Opens the iOS share sheet for plain text from the top-most screen,
/// like Android's createChooser(ACTION_SEND). Presented from UIKit so it
/// also works from inside a sheet; on iPad it pops over the screen centre.
enum ShareSheet {
    static func share(fileURL: URL) {
        present(items: [fileURL])
    }

    static func share(text: String) {
        present(items: [text])
    }

    private static func present(items: [Any]) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
                ?? scenes.first?.windows.first,
              var top = window.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(activity, animated: true)
    }
}

// MARK: - Chip and tag

/// The app's one chip: a 34pt capsule with centred text. Selected
/// is filled with its role colour and on-colour text; unselected
/// sits on the surface variant with role text and outline. Role
/// follows the colour law (System/Auto/Unbar = main,
/// manual/Custom/Import/Network/Scan = accent).
struct UnbarChip: View {
    var title: String
    var selected: Bool
    var role: PaletteRole = .main
    var systemImage: String?
    var busy: Bool = false
    /// Capsule by default; the Servers toggle chips use 8pt corners.
    var cornerRadius: CGFloat = 17
    var expands: Bool = false
    var action: () -> Void
    @ObservedObject private var palette = Palette.shared

    init(_ title: String, selected: Bool, role: PaletteRole = .main,
                systemImage: String? = nil, busy: Bool = false,
                cornerRadius: CGFloat = 17, expands: Bool = false,
                action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.role = role
        self.systemImage = systemImage
        self.busy = busy
        self.cornerRadius = cornerRadius
        self.expands = expands
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 4) {
                if busy {
                    ActivityIndicator(color: selected ? palette.onUIColor(role)
                                                      : palette.uiColor(role))
                } else if let systemImage = systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
                    .multilineTextAlignment(.center)
            }
            .font(.system(size: 15, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 14)
            .frame(maxWidth: expands ? .infinity : nil)
            .frame(height: 34, alignment: .center)
            .background(selected ? palette.color(role) : Color("SurfaceVariant"))
            .foregroundColor(selected ? palette.onColor(role) : palette.color(role))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(palette.color(role), lineWidth: selected ? 0 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleOnPressStyle())
        // VoiceOver reads the chosen chip as selected.
        .accessibility(addTraits: selected ? [.isSelected] : [])
    }
}

/// A small centred tag/pill: filled with a role colour (on-colour
/// text) or tinted (role colour at low opacity, role text).
struct UnbarTag: View {
    var title: String
    var role: PaletteRole = .main
    var filled: Bool = true
    var cornerRadius: CGFloat = 8
    @ObservedObject private var palette = Palette.shared

    init(_ title: String, role: PaletteRole = .main,
                filled: Bool = true, cornerRadius: CGFloat = 8) {
        self.title = title
        self.role = role
        self.filled = filled
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .multilineTextAlignment(.center)
            .foregroundColor(filled ? palette.onColor(role) : palette.color(role))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(filled ? palette.color(role) : palette.color(role).opacity(0.14)))
    }
}

// MARK: - Logo

/// The Home header logo: two-layer, following the palette
/// ("Un" main, "bar" accent) with the tagline under it. The
/// About and Splash logos keep the fixed brand artwork.
struct UnbarLogoView: View {
    @ObservedObject private var palette = Palette.shared

    init() {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Un")
                    .foregroundColor(palette.main)
                // High contrast keeps the logo orange: a logo is
                // brand art (Android brandVectorResource themedMain).
                Text("bar")
                    .foregroundColor(palette.highContrast
                                     ? Palette.brandAccentLight.color
                                     : palette.accent)
            }
            .font(.system(size: 24, weight: .heavy))
            .lineLimit(1)
            Text("by Break The Barriers")
                .font(.system(size: 8.5, weight: .medium))
                .foregroundColor(Color("Muted"))
                .lineLimit(1)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibility(label: Text("Unbar"))
    }
}

// MARK: - Spinner

/// The app's one spinner: a small UIKit activity indicator.
/// An explicit colour tints it; without one it is accent, the
/// colour of the actions that usually wait (scan, add, import).
struct ActivityIndicator: UIViewRepresentable {
    private let color: UIColor?

    init(color: UIColor? = nil) {
        self.color = color
    }

    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let view = UIActivityIndicatorView(style: .medium)
        view.color = color ?? Palette.shared.uiAccent
        view.startAnimating()
        return view
    }

    func updateUIView(_ uiView: UIActivityIndicatorView, context: Context) {
        uiView.color = color ?? Palette.shared.uiAccent
    }
}
