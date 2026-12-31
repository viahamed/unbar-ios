// A11y.swift — VoiceOver helpers and the High contrast card outline
// (1.1.1, the iOS side of Android's TalkBack work and its
// AppThemeMode.HIGH_CONTRAST).
//
// Everything for VoiceOver here is spoken only: nothing is drawn and
// no layout or colour changes. The outline is drawn only while the
// High contrast theme is on, inside the card's bounds, so no size
// changes there either.

import SwiftUI
import UIKit

enum A11y {
    /// Speaks `text` through VoiceOver (no-op when VoiceOver is off).
    /// Used for changes that only show as a colour or an icon, such as
    /// the connection status pill (Android: a polite live region).
    static func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning, !text.isEmpty else { return }
        // A short delay so the announcement is not cut off by the
        // focus change or screen update that came with the change.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    private static func isDigits(_ part: Substring) -> Bool {
        !part.isEmpty && part.allSatisfy { ch in ch.isNumber }
    }

    /// "On" / "Off" in the app language, for switches.
    static func onOff(_ isOn: Bool) -> String {
        LocalizationManager.shared.tr(isOn ? "a11y.on" : "a11y.off")
    }

    /// A Home / History / Servers value as VoiceOver should say it, in
    /// the app language: "1.2 MB/s" -> "1.2 megabytes per second",
    /// "412 ms" -> "412 milliseconds", "01:02:03" -> "1 hours,
    /// 2 minutes, 3 seconds", "39/128" -> "39 of 128", "—" -> "Not
    /// available". Anything else is returned as it is. The visible
    /// text is never changed (Android spokenValue).
    static func spokenValue(_ raw: String) -> String {
        let loc = LocalizationManager.shared
        let v = raw
            .replacingOccurrences(of: "\u{200E}", with: "")
            .replacingOccurrences(of: "\u{2066}", with: "")
            .replacingOccurrences(of: "\u{2069}", with: "")
            .trimmingCharacters(in: .whitespaces)
        if v.isEmpty || v == "—" || v == "-" { return loc.tr("a11y.no_value") }
        let colon = v.split(separator: ":", omittingEmptySubsequences: false)
        if colon.count == 3, colon.allSatisfy(isDigits),
           let h = Int(colon[0]), let m = Int(colon[1]), let s = Int(colon[2]) {
            return loc.tr("a11y.duration", h, m, s)
        }
        let slash = v.split(separator: "/", omittingEmptySubsequences: false)
        if slash.count == 2, slash.allSatisfy(isDigits) {
            return loc.tr("a11y.x_of_y", String(slash[0]), String(slash[1]))
        }
        let perSecond = v.hasSuffix("/s")
        let base = perSecond
            ? String(v.dropLast(2)).trimmingCharacters(in: .whitespaces)
            : v
        var spoken = base
        if let space = base.lastIndex(of: " "), space > base.startIndex {
            let number = String(base[..<space])
            switch String(base[base.index(after: space)...]) {
            case "B": spoken = loc.tr("a11y.unit_bytes", number)
            case "KB": spoken = loc.tr("a11y.unit_kb", number)
            case "MB": spoken = loc.tr("a11y.unit_mb", number)
            case "GB": spoken = loc.tr("a11y.unit_gb", number)
            case "TB": spoken = loc.tr("a11y.unit_tb", number)
            case "ms": spoken = loc.tr("a11y.milliseconds", number)
            default: break
            }
        }
        return perSecond ? loc.tr("a11y.per_second", spoken) : spoken
    }
}

/// High contrast only: a visible black outline on a card that
/// otherwise has none (Android Modifier.hcOutline). A strokeBorder
/// draws inside the bounds, so nothing moves. No-op in every other
/// theme.
private struct HighContrastOutline: ViewModifier {
    @ObservedObject private var palette = Palette.shared
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content.overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.black, lineWidth: 1.5)
                .opacity(palette.highContrast ? 1 : 0)
                .allowsHitTesting(false)
                .accessibility(hidden: true)
        )
    }
}

extension View {
    func hcOutline(cornerRadius: CGFloat) -> some View {
        modifier(HighContrastOutline(cornerRadius: cornerRadius))
    }
}
