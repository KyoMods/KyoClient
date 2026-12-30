// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import SwiftUI
import UIKit

/// Squircle preview of a KyoClient app icon with a hairline border matching KyoSign.
struct KyoClientIconThumbnail: View {
    let icon: KyoClientIcon
    let image: UIImage?
    let size: CGFloat

    private var cornerRadius: CGFloat { size * 0.225 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(red: 0.067, green: 0.075, blue: 0.098)
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: size * 0.44, weight: .semibold))
                        .foregroundStyle(icon.accentColor)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(.primary.opacity(0.14), lineWidth: 0.75)
        }
        .accessibilityHidden(true)
    }
}

/// Grouped icon picker matching KyoSign's AppIconPickerView.
struct AppIconPickerView: View {
    let manager: AppIconManager

    @Environment(\.scenePhase) private var scenePhase

    private struct IconSection: Identifiable {
        let title: String
        let icons: [KyoClientIcon]
        var id: String { title }
    }

    private let sections: [IconSection] = [
        .init(title: "Основные", icons: [.classic, .oled]),
        .init(title: "Сезоны", icons: [.sunset, .spring, .summer, .autumn, .frost]),
        .init(title: "Праздники", icons: [.halloween, .christmas]),
    ]

    var body: some View {
        Form {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.icons) { icon in
                        iconRow(icon)
                    }
                }
            }

            if let error = manager.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } else if !manager.supportsAlternateIcons {
                Section {
                    Text("Смена иконки приложения не поддерживается на этом устройстве.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Иконка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if manager.selected != .classic {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сбросить") {
                        choose(.classic)
                    }
                    .disabled(manager.applying != nil)
                }
            }
        }
        .onAppear { manager.sync() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { manager.sync() }
        }
        .sensoryFeedback(.success, trigger: manager.selected)
    }

    private func iconRow(_ icon: KyoClientIcon) -> some View {
        let isSelected = manager.selected == icon
        let isApplying = manager.applying == icon

        return Button {
            choose(icon)
        } label: {
            HStack(spacing: 16) {
                KyoClientIconThumbnail(icon: icon, image: manager.image(for: icon), size: 54)

                VStack(alignment: .leading, spacing: 2) {
                    Text(icon.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(icon.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                if isApplying {
                    ProgressView()
                } else if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
            .padding(.vertical, 2)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(manager.applying != nil)
        .accessibilityLabel("\(icon.title), \(icon.subtitle)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    private func choose(_ icon: KyoClientIcon) {
        Task { await manager.select(icon) }
    }
}
