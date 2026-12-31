// UnbarDialog.swift — the app's dialog: a card with an accent
// frame over a dimmed screen, instead of the system alert. Warning
// and delete dialogs carry the two-layer warning icon (main frame,
// accent mark). The primary button is filled with its role colour
// (main for ordinary confirmations, accent for delete/warning
// actions); the secondary button is neutral.

import SwiftUI

extension View {
    /// Presents the dialog while `isPresented` is true. Tapping the
    /// dimmed area or the secondary button dismisses it; the
    /// primary button dismisses and then runs its action.
    func unbarDialog(isPresented: Binding<Bool>,
                     title: String,
                     message: String,
                     warning: Bool = false,
                     primaryTitle: String,
                     primaryRole: PaletteRole = .main,
                     primaryAction: @escaping () -> Void,
                     secondaryTitle: String? = nil,
                     secondaryAction: (() -> Void)? = nil) -> some View {
        modifier(UnbarDialogModifier(isPresented: isPresented,
                                     title: title,
                                     message: message,
                                     warning: warning,
                                     primaryTitle: primaryTitle,
                                     primaryRole: primaryRole,
                                     primaryAction: primaryAction,
                                     secondaryTitle: secondaryTitle,
                                     secondaryAction: secondaryAction))
    }
}

private struct UnbarDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    var title: String
    var message: String
    var warning: Bool
    var primaryTitle: String
    var primaryRole: PaletteRole
    var primaryAction: () -> Void
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?

    func body(content: Content) -> some View {
        ZStack {
            content
            if isPresented {
                Color.black.opacity(0.45)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture { dismiss(secondaryAction) }
                UnbarDialogCard(title: title,
                                message: message,
                                warning: warning,
                                primaryTitle: primaryTitle,
                                primaryRole: primaryRole,
                                primaryAction: { dismiss(primaryAction) },
                                secondaryTitle: secondaryTitle,
                                secondaryAction: { dismiss(secondaryAction) })
                    .padding(.horizontal, 28)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isPresented)
    }

    private func dismiss(_ action: (() -> Void)?) {
        isPresented = false
        action?()
    }
}

private struct UnbarDialogCard: View {
    @ObservedObject private var palette = Palette.shared
    var title: String
    var message: String
    var warning: Bool
    var primaryTitle: String
    var primaryRole: PaletteRole
    var primaryAction: () -> Void
    var secondaryTitle: String?
    var secondaryAction: () -> Void

    private var messageText: some View {
        Text(message)
            .font(.subheadline)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                if warning {
                    WarningIcon()
                }
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !message.isEmpty {
                if message.count > 400 {
                    // Long text (release notes) scrolls inside the card.
                    ScrollView {
                        messageText
                    }
                    .frame(maxHeight: 320)
                } else {
                    messageText
                }
            }
            HStack(alignment: .center, spacing: 10) {
                Spacer(minLength: 0)
                if let secondaryTitle = secondaryTitle {
                    Button(action: secondaryAction) {
                        Text(secondaryTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                            .padding(.horizontal, 16)
                            .frame(height: 40, alignment: .center)
                            .overlay(Capsule().stroke(Color("Outline"), lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
                Button(action: primaryAction) {
                    Text(primaryTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(palette.onColor(primaryRole))
                        .padding(.horizontal, 18)
                        .frame(height: 40, alignment: .center)
                        .background(Capsule().fill(palette.color(primaryRole)))
                        .contentShape(Capsule())
                }
                .buttonStyle(ScaleOnPressStyle())
            }
        }
        .padding(20)
        .frame(maxWidth: 380, alignment: .leading)
        .background(Color("Surface"))
        .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous)
                .stroke(palette.accent, lineWidth: 1.5)
        )
        .shadow(color: Color.black.opacity(0.25), radius: 18, x: 0, y: 6)
    }
}

/// The two-layer warning icon: a main-colour triangle frame with an
/// accent exclamation mark.
struct WarningIcon: View {
    @ObservedObject private var palette = Palette.shared
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: size / 2, y: 2))
                path.addLine(to: CGPoint(x: size - 2, y: size - 3))
                path.addLine(to: CGPoint(x: 2, y: size - 3))
                path.closeSubpath()
            }
            .stroke(palette.main, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
            Text("!")
                .font(.system(size: size * 0.52, weight: .bold))
                .foregroundColor(palette.accent)
                .offset(y: size * 0.10)
        }
        .frame(width: size, height: size)
        // VoiceOver reads it as "Warning" (1.1.1; was hidden).
        .accessibilityElement(children: .ignore)
        .accessibility(label: Text(LocalizationManager.shared.tr("a11y.warning")))
        .accessibility(addTraits: .isImage)
    }
}
