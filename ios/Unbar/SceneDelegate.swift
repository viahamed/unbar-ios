// SceneDelegate.swift — hosts the SwiftUI root view and handles
// `unbar://add?c=...` config links and `unbar://toggle` links.

import UIKit
import SwiftUI

public class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    public var window: UIWindow?
    /// A toggle confirmation is already on screen; further toggle
    /// links are ignored until the user answers it.
    private var toggleConfirmationShowing = false

    public func scene(_ scene: UIScene,
                      willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let contentView = ContentView()
            .environmentObject(AppSettings.shared)
            .environmentObject(VPNManager.shared)
            .environmentObject(StatsStore.shared)
            .environmentObject(LocalizationManager.shared)
            .environmentObject(ThemeManager.shared)
            .environmentObject(TabRouter.shared)
        // Translucent top bar, before any bar exists.
        UnbarTopBar.apply()
        let window = UIWindow(windowScene: windowScene)
        // Saved Light/Dark/System on the window BEFORE it is
        // visible, so the first (splash) frame is already in the
        // app theme even when it differs from the phone theme.
        // (The static LaunchScreen storyboard before this is drawn
        // by iOS from the phone appearance only; it cannot read
        // the in-app choice.)
        ThemeManager.shared.apply(to: window)
        window.rootViewController = UIHostingController(rootView: contentView)
        self.window = window
        window.makeKeyAndVisible()
        // Page background for List/Form screens (light #F2F6FB,
        // dark #101722; rows on Surface, light #FFFFFF, dark
        // #18212E). iOS 14 has no per-list SwiftUI background API,
        // so the table colours are set once here. ScrollView
        // screens set it directly instead. (iOS 16+ draws Form/List
        // with a collection view, which keeps the system grouped
        // colours.)
        UITableView.appearance().backgroundColor = UIColor(named: "AppBackground") ?? UIColor.systemGroupedBackground
        UITableViewCell.appearance().backgroundColor = UIColor(named: "Surface") ?? UIColor.secondarySystemGroupedBackground
        for context in connectionOptions.urlContexts {
            openURL(context.url)
        }
        if let shortcut = connectionOptions.shortcutItem {
            handleShortcut(shortcut)
        }
    }

    public func windowScene(_ windowScene: UIWindowScene,
                            performActionFor shortcutItem: UIApplicationShortcutItem,
                            completionHandler: @escaping (Bool) -> Void) {
        completionHandler(handleShortcut(shortcutItem))
    }

    /// Home-screen icon quick action. Unlike a `unbar://toggle`
    /// link, this can only be triggered by the user long-pressing
    /// the app icon, so it toggles directly without confirmation.
    @discardableResult
    private func handleShortcut(_ shortcut: UIApplicationShortcutItem) -> Bool {
        guard shortcut.type == "org.breakthebarriers.unbar.toggle" else { return false }
        VPNManager.shared.toggleFromWidget {}
        return true
    }

    public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            openURL(context.url)
        }
    }

    /// Handles an `unbar://add?c=...` link: parses the server and
    /// hands it to the UI for confirmation. Nothing is added or
    /// activated here — ContentView shows a confirmation dialog
    /// (name, zone, key fingerprint, resolver effect) first, and
    /// only adds the server, without activating it, if the user
    /// confirms. Staging it on AppSettings (rather than posting a
    /// notification) also survives a cold start from the link, when
    /// the view has not subscribed yet.
    private func openURL(_ url: URL) {
        guard url.scheme == ConfigCodec.scheme else { return }
        // Home-screen widget links: unbar://open only opens the app
        // (the widget body), and unbar://toggle is the Connect/
        // Disconnect button on iOS 14-16 (iOS 17+ runs it in place
        // with an App Intent).
        if url.host == "open" { return }
        if url.host == "toggle" {
            confirmToggle()
            return
        }
        guard let config = ConfigCodec.importConfig(from: url.absoluteString) else { return }
        AppSettings.shared.pendingImportResolvers = config.resolvers
        AppSettings.shared.pendingImport = config.server
    }

    /// A toggle link can be opened by any app or web page, so it
    /// must never connect or — worse, bypassing the kill switch —
    /// disconnect the VPN by itself. The user confirms in the app
    /// first, with the action named for the live tunnel state;
    /// only then does the toggle run.
    private func confirmToggle() {
        guard !toggleConfirmationShowing else { return }
        toggleConfirmationShowing = true
        VPNManager.shared.currentStateForToggle { [weak self] state in
            guard let self = self else { return }
            let disconnecting: Bool
            switch state {
            case .connected, .connecting, .disconnecting, .reasserting:
                disconnecting = true
            case .disconnected, .invalid:
                disconnecting = false
            }
            let loc = LocalizationManager.shared
            let alert = UIAlertController(
                title: loc.tr(disconnecting ? "toggle.confirm.disconnect_title"
                                            : "toggle.confirm.connect_title"),
                message: loc.tr(disconnecting ? "toggle.confirm.disconnect_message"
                                              : "toggle.confirm.connect_message"),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: loc.tr("common.cancel"), style: .cancel) { [weak self] _ in
                self?.toggleConfirmationShowing = false
            })
            alert.addAction(UIAlertAction(
                title: loc.tr(disconnecting ? "home.disconnect" : "home.connect"),
                style: disconnecting ? .destructive : .default) { [weak self] _ in
                self?.toggleConfirmationShowing = false
                VPNManager.shared.toggleFromWidget {}
            })
            // Present on the topmost controller, after the window is
            // up (a cold start from the link presents too early
            // otherwise).
            DispatchQueue.main.async { [weak self] in
                guard let self = self, let root = self.window?.rootViewController else {
                    self?.toggleConfirmationShowing = false
                    return
                }
                var top = root
                while let presented = top.presentedViewController {
                    top = presented
                }
                top.present(alert, animated: true)
            }
        }
    }
}
