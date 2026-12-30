// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import SwiftUI
import UIKit

/// Alternate Home Screen icons bundled with KyoClient (KyoVPN collection).
enum KyoClientIcon: String, CaseIterable, Identifiable, Sendable {
    case classic
    case oled
    case sunset
    case spring
    case summer
    case autumn
    case frost
    case halloween
    case christmas

    var id: String { rawValue }

    var alternateIconName: String? {
        switch self {
        case .classic: nil
        case .oled: "KyoClientOLED"
        case .sunset: "KyoClientSunset"
        case .spring: "KyoClientSpring"
        case .summer: "KyoClientSummer"
        case .autumn: "KyoClientAutumn"
        case .frost: "KyoClientFrost"
        case .halloween: "KyoClientHalloween"
        case .christmas: "KyoClientChristmas"
        }
    }

    var resourceName: String {
        switch self {
        case .classic: "AppIcon60x60@3x"
        case .oled: "KyoClientOLED60x60@3x"
        case .sunset: "KyoClientSunset60x60@3x"
        case .spring: "KyoClientSpring60x60@3x"
        case .summer: "KyoClientSummer60x60@3x"
        case .autumn: "KyoClientAutumn60x60@3x"
        case .frost: "KyoClientFrost60x60@3x"
        case .halloween: "KyoClientHalloween60x60@3x"
        case .christmas: "KyoClientChristmas60x60@3x"
        }
    }

    var title: String {
        switch self {
        case .classic: "Classic"
        case .oled: "OLED"
        case .sunset: "Sunset"
        case .spring: "Spring"
        case .summer: "Summer"
        case .autumn: "Autumn"
        case .frost: "Frost"
        case .halloween: "Halloween"
        case .christmas: "Christmas"
        }
    }

    var subtitle: String {
        switch self {
        case .classic: "Фирменный голубой на графите"
        case .oled: "Ледяное серебро на чёрном"
        case .sunset: "Тёплый закатный градиент"
        case .spring: "Цветение сакуры в сумерках"
        case .summer: "Бирюзовая волна и солнце"
        case .autumn: "Янтарный свет и осенние листья"
        case .frost: "Снежинки и морозный синий"
        case .halloween: "Лунный свет и хэллоуин"
        case .christmas: "Зимний снег и праздник"
        }
    }

    var accentColor: Color {
        switch self {
        case .classic: Color(red: 0.34, green: 0.69, blue: 0.94)
        case .oled: Color(red: 0.72, green: 0.80, blue: 0.88)
        case .sunset: Color(red: 0.91, green: 0.56, blue: 0.66)
        case .spring: Color(red: 0.93, green: 0.58, blue: 0.75)
        case .summer: Color(red: 0.28, green: 0.80, blue: 0.76)
        case .autumn: Color(red: 0.92, green: 0.57, blue: 0.32)
        case .frost: Color(red: 0.52, green: 0.79, blue: 0.95)
        case .halloween: Color(red: 0.97, green: 0.54, blue: 0.28)
        case .christmas: Color(red: 0.91, green: 0.34, blue: 0.39)
        }
    }

    static func from(alternateIconName name: String?) -> KyoClientIcon {
        guard let name else { return .classic }
        return allCases.first { $0.alternateIconName == name } ?? .classic
    }
}

@MainActor @Observable
final class AppIconManager {
    private(set) var selected: KyoClientIcon
    private(set) var applying: KyoClientIcon?
    var error: String?

    @ObservationIgnored private var imageCache: [KyoClientIcon: UIImage] = [:]

    var supportsAlternateIcons: Bool {
        UIApplication.shared.supportsAlternateIcons
    }

    init() {
        selected = KyoClientIcon.from(alternateIconName: UIApplication.shared.alternateIconName)
    }

    func sync() {
        guard applying == nil else { return }
        selected = KyoClientIcon.from(alternateIconName: UIApplication.shared.alternateIconName)
    }

    func image(for icon: KyoClientIcon) -> UIImage? {
        if let cached = imageCache[icon] {
            return cached
        }
        let loaded = Bundle.main.url(forResource: icon.resourceName, withExtension: "png")
            .flatMap { UIImage(contentsOfFile: $0.path) }
            ?? UIImage(named: icon.resourceName)
            ?? (icon == .classic ? UIImage(named: "kyoclient-icon") : nil)
        if let loaded {
            imageCache[icon] = loaded
        }
        return loaded
    }

    func select(_ icon: KyoClientIcon) async {
        error = nil
        guard applying == nil, icon != selected else { return }
        guard supportsAlternateIcons else {
            error = "Смена иконки не поддерживается на этом устройстве."
            return
        }

        applying = icon
        defer { applying = nil }

        do {
            try await UIApplication.shared.setAlternateIconName(icon.alternateIconName)
            selected = icon
        } catch {
            selected = KyoClientIcon.from(alternateIconName: UIApplication.shared.alternateIconName)
            self.error = error.localizedDescription
        }
    }
}
