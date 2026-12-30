// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(VPNStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iconManager = AppIconManager()
    @AppStorage(Appearance.styleKey) private var styleRaw = UIUserInterfaceStyle.unspecified.rawValue
    @AppStorage(Appearance.tintKey) private var tintHex = Appearance.defaultTintHex

    var body: some View {
        ServersView(iconManager: iconManager)
            .tint(Appearance.color(hex: tintHex))
            .preferredColorScheme(Appearance.colorScheme(for: styleRaw))
            .onAppear {
                Appearance.applyToWindows(styleRaw: styleRaw, tintHex: tintHex)
                iconManager.sync()
            }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    iconManager.sync()
                }
            }
            .onChange(of: styleRaw) { _, newValue in
                Appearance.applyToWindows(styleRaw: newValue, tintHex: tintHex)
            }
            .onChange(of: tintHex) { _, newHex in
                Appearance.applyToWindows(styleRaw: styleRaw, tintHex: newHex)
            }
            .overlay(alignment: .top) {
                if let toast = store.toastMessage {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.thinMaterial, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
                        }
                        .padding(.top, 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(Appearance.stateChange, value: store.toastMessage)
            .alert("Ошибка", isPresented: Binding(
                get: { store.activeError != nil },
                set: { if !$0 { store.activeError = nil } }
            )) {
                Button("ОК", role: .cancel) {
                    store.activeError = nil
                }
            } message: {
                Text(store.activeError ?? "")
            }
    }
}
