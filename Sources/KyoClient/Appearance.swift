// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import SwiftUI
import UIKit

/// App-wide appearance matching KyoSign: system/light/dark style, accent presets, and semantic tones.
enum Appearance {
    static let styleKey = "kyoclient.userInterfaceStyle"
    static let tintKey = "kyoclient.tintColor"
    static let defaultTintHex = "#369FEA"
    static let feedback = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.14)
    static let stateChange = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)

    static let semanticGreen = Color(red: 0.16, green: 0.72, blue: 0.35)
    static let semanticOrange = Color(red: 0.90, green: 0.54, blue: 0.08)
    static let semanticRed = Color(red: 0.88, green: 0.27, blue: 0.25)

    struct TintPreset: Identifiable, Hashable {
        let name: String
        let hex: String
        var id: String { hex }
    }

    static let presets: [TintPreset] = [
        .init(name: "Classic", hex: defaultTintHex),
        .init(name: "Индиго", hex: "#5E5CE6"),
        .init(name: "Барвинок", hex: "#848EF9"),
        .init(name: "Лаванда", hex: "#B496DC"),
        .init(name: "Ягода", hex: "#FF7A83"),
        .init(name: "Синий", hex: "#4161F1"),
        .init(name: "Изумруд", hex: "#34C759"),
        .init(name: "Малина", hex: "#FF2D55"),
        .init(name: "Янтарь", hex: "#FF9500"),
        .init(name: "Кобальт", hex: "#4860E8"),
        .init(name: "Голубой", hex: "#5394F7"),
        .init(name: "Роза", hex: "#E18AAB"),
    ]

    static func colorScheme(for styleRaw: Int) -> ColorScheme? {
        switch UIUserInterfaceStyle(rawValue: styleRaw) {
        case .light: .light
        case .dark: .dark
        default: nil
        }
    }

    static func color(hex: String) -> Color {
        Color(uiColor: uiColor(hex: hex))
    }

    static func uiColor(hex: String) -> UIColor {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return .systemIndigo
        }
        if hex.caseInsensitiveCompare(defaultTintHex) == .orderedSame {
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.40, green: 0.73, blue: 0.95, alpha: 1)
                    : UIColor(red: 0.02, green: 0.39, blue: 0.68, alpha: 1)
            }
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    static func hexString(from color: Color) -> String {
        let ui = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return defaultTintHex
        }
        return String(
            format: "#%02X%02X%02X",
            Int(round(min(max(r, 0), 1) * 255)),
            Int(round(min(max(g, 0), 1) * 255)),
            Int(round(min(max(b, 0), 1) * 255))
        )
    }

    static func latencyColor(_ ms: Int?) -> Color {
        guard let ms else { return .secondary }
        if ms < 120 { return semanticGreen }
        if ms < 300 { return semanticOrange }
        return semanticRed
    }

    @MainActor
    static func applyToWindows(styleRaw: Int, tintHex: String) {
        let style = UIUserInterfaceStyle(rawValue: styleRaw) ?? .unspecified
        let tint = uiColor(hex: tintHex)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
                window.tintColor = tint
            }
        }
    }
}

struct AppearanceView: View {
    @AppStorage(Appearance.styleKey) private var styleRaw = UIUserInterfaceStyle.unspecified.rawValue
    @AppStorage(Appearance.tintKey) private var selectedColorHex = Appearance.defaultTintHex

    private var tintColorBinding: Binding<Color> {
        Binding(
            get: { Appearance.color(hex: selectedColorHex) },
            set: { selectedColorHex = Appearance.hexString(from: $0) }
        )
    }

    var body: some View {
        Form {
            Section {
                Picker("Оформление", selection: $styleRaw) {
                    Text("Системное").tag(UIUserInterfaceStyle.unspecified.rawValue)
                    Text("Светлое").tag(UIUserInterfaceStyle.light.rawValue)
                    Text("Тёмное").tag(UIUserInterfaceStyle.dark.rawValue)
                }
                .pickerStyle(.segmented)
            }

            Section("Акцентный цвет") {
                AppearanceTintStrip(selectedColorHex: $selectedColorHex)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                ColorPicker("Свой цвет акцента", selection: tintColorBinding, supportsOpacity: false)
                if selectedColorHex.caseInsensitiveCompare(Appearance.defaultTintHex) != .orderedSame {
                    Button("Сбросить акцент") {
                        selectedColorHex = Appearance.defaultTintHex
                    }
                }
            }
        }
        .navigationTitle("Оформление")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: styleRaw) { _, newValue in
            Appearance.applyToWindows(styleRaw: newValue, tintHex: selectedColorHex)
        }
        .onChange(of: selectedColorHex) { _, newHex in
            Appearance.applyToWindows(styleRaw: styleRaw, tintHex: newHex)
        }
    }
}

private struct AppearanceTintStrip: View {
    @Binding var selectedColorHex: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: [GridItem(.fixed(100))], spacing: 12) {
                ForEach(Appearance.presets) { preset in
                    let color = Appearance.color(hex: preset.hex)
                    let isSelected = selectedColorHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                    VStack(spacing: 8) {
                        Circle()
                            .fill(color)
                            .frame(width: 30, height: 30)
                            .overlay {
                                Circle()
                                    .strokeBorder(.black.opacity(0.24), lineWidth: 2)
                            }
                        Text(preset.name)
                            .font(.subheadline)
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                    }
                    .frame(width: 112, height: 96)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(isSelected ? color : .clear, lineWidth: 2)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .onTapGesture {
                        selectedColorHex = preset.hex
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
