// ToggleVPNIntent.swift — (iOS, ports Android
// ToggleWidgetAction) the widget's Connect/Disconnect button and the
// Live Activity's Disconnect button on iOS 17+.
//
// It is a LiveActivityIntent, so iOS runs perform in the APP's process
// (launched in the background when needed), which owns the VPN
// configuration — a widget extension cannot start or stop the VPN
// itself. Compiled into both targets (the intent type must exist in the
// widget that shows the button and the app that runs it); the widget
// build has UNBAR_WIDGET set and never runs perform.
//
// It reads the LIVE tunnel state (not the widget's stored one):
// connected/connecting/disconnecting -> disconnect, otherwise
// connect. With no server the widget shows a link that opens the app
// instead of this button.
//
// Authentication is required before it runs: the button sits on the
// Lock Screen (Live Activity) and the home screen, and disconnecting
// there would bypass the kill switch for anyone holding the phone.
// One intent serves both directions and the policy is static, so
// connecting asks too — the safe side to err on.

import Foundation
#if canImport(AppIntents)
import AppIntents

@available(iOS 17.0, *)
public struct ToggleVPNIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Connect or disconnect Unbar"
    public static var description = IntentDescription("Connects or disconnects the Unbar tunnel.")
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    public init() {}

    public func perform() async throws -> some IntentResult {
        #if !UNBAR_WIDGET
        await WidgetToggle.run()
        #endif
        return .result()
    }
}
#endif
