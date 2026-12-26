// ColorPickerView.swift — pick a custom main or accent colour:
// hue / saturation / lightness sliders, a hex field and a live
// preview. No presets; the colour is used exactly as picked in
// both themes. Reset returns the role to the Unbar default.

import SwiftUI

struct ColorPickerView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var loc: LocalizationManager
    @Environment(\.presentationMode) private var presentationMode
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var palette = Palette.shared

    var role: PaletteRole

    @State private var hue: Double = 0
    @State private var saturation: Double = 0
    @State private var lightness: Double = 0
    @State private var hexText: String = ""
    @State private var loaded = false

    private var current: RGBColor {
        RGBColor(hue: hue, saturation: saturation, lightness: lightness)
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    preview
                    sliderRow(title: loc.tr("settings.color_hue"),
                              value: $hue, range: 0...360)
                    sliderRow(title: loc.tr("settings.color_saturation"),
                              value: $saturation, range: 0...1)
                    sliderRow(title: loc.tr("settings.color_lightness"),
                              value: $lightness, range: 0...1)
                    HStack {
                        Text(loc.tr("settings.color_hex"))
                        Spacer()
                        TextField("#RRGGBB", text: $hexText, onCommit: commitHex)
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                Section {
                    Button(action: reset) {
                        Text(loc.tr("settings.color_reset"))
                            .foregroundColor(palette.accent)
                    }
                    .buttonStyle(ScaleOnPressStyle())
                }
            }
            .navigationBarTitle(loc.tr(role == .main
                                       ? "settings.color_main"
                                       : "settings.color_accent"),
                                displayMode: .inline)
            .navigationBarItems(trailing: Button(action: {
                presentationMode.wrappedValue.dismiss()
            }) {
                Text(loc.tr("common.close"))
                    .foregroundColor(.primary)
            })
            .onAppear(perform: load)
            .onDisappear {
                // The widget reads the saved colours; ask it to redraw.
                WidgetState.reload()
            }
        }
        .environment(\.layoutDirection, loc.isRTL ? .rightToLeft : .leftToRight)
    }

    private var preview: some View {
        HStack(alignment: .center, spacing: 14) {
            Circle()
                .fill(current.color)
                .frame(width: 52, height: 52)
                .overlay(Circle().stroke(Color("Outline"), lineWidth: 1))
            VStack(alignment: .leading, spacing: 8) {
                Text(current.hexString)
                    .font(.system(.body, design: .monospaced))
                    .environment(\.layoutDirection, .leftToRight)
                Text(loc.tr("settings.color_preview"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(current.onColor)
                    .padding(.horizontal, 14)
                    .frame(height: 32, alignment: .center)
                    .background(Capsule().fill(current.color))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private func sliderRow(title: String, value: Binding<Double>,
                           range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundColor(.secondary)
            Slider(value: Binding(get: { value.wrappedValue },
                                  set: { newValue in
                                      value.wrappedValue = newValue
                                      apply()
                                  }),
                   in: range)
                .accentColor(current.color)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let rgb = palette.rgb(role, dark: colorScheme == .dark)
        let hsl = rgb.hsl
        hue = hsl.hue
        saturation = hsl.saturation
        lightness = hsl.lightness
        hexText = rgb.hexString
    }

    /// Writes the picked colour through at once, so the whole app
    /// previews it live behind the sheet.
    private func apply() {
        let hex = current.hexString
        hexText = hex
        if role == .main {
            settings.customMainColor = hex
        } else {
            settings.customAccentColor = hex
        }
    }

    private func commitHex() {
        guard let rgb = RGBColor(hex: hexText) else {
            hexText = current.hexString
            return
        }
        let hsl = rgb.hsl
        hue = hsl.hue
        saturation = hsl.saturation
        lightness = hsl.lightness
        apply()
    }

    private func reset() {
        if role == .main {
            settings.customMainColor = ""
        } else {
            settings.customAccentColor = ""
        }
        let rgb = palette.rgb(role, dark: colorScheme == .dark)
        let hsl = rgb.hsl
        hue = hsl.hue
        saturation = hsl.saturation
        lightness = hsl.lightness
        hexText = rgb.hexString
    }
}
