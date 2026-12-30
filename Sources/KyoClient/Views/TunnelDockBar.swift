// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import KyoShared
import SwiftUI

struct TunnelDockBar: View {
    @Environment(VPNStore.self) private var store

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Appearance.tintKey) private var tintHex = Appearance.defaultTintHex

    private var fill: Color {
        if connected { return Appearance.color(hex: tintHex) }
        return scheme == .dark ? Color(white: 0.28) : Color(white: 0.88)
    }

    private var ink: Color {
        guard connected else { return scheme == .dark ? .white : .black }
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let color = Appearance.uiColor(hex: tintHex).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        func linear(_ channel: CGFloat) -> CGFloat {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        return luminance > 0.179 ? .black : .white
    }

    private var busy: Bool { store.isPreparingTunnel || store.connectionState.isBusy }
    private var connected: Bool { store.connectionState == .connected }
    private var canPing: Bool {
        guard let node = store.selectedNode else { return false }
        return node.proto != .customJSON && node.port > 0
    }

    private var action: String {
        if store.isPreparingTunnel { return "Подключение…" }
        if busy { return store.connectionState.title }
        return connected ? "Отключить" : "Подключить"
    }

    private var ping: String {
        if let ms = store.selectedLatencyMs { return "\(ms) мс" }
        return store.selectedNode?.lastTestedAt == nil ? "Пинг" : "Нет ответа"
    }

    private var speed: String {
        guard let value = store.speedTestMbps else { return "Скорость" }
        return value.formatted(.number.precision(.fractionLength(value < 100 ? 1 : 0))) + " Мбит/с"
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                Task { await store.toggleConnection() }
            } label: {
                ZStack {
                    actionLabel
                        .id(action)
                        .transition(.opacity)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 8)
                .frame(width: 144, height: 44)
                .foregroundStyle(ink)
                .background(fill, in: Capsule())
                .contentShape(.capsule)
                .animation(reduceMotion ? Appearance.feedback : Appearance.stateChange, value: action)
                .animation(Appearance.stateChange, value: tintHex)
            }
            .disabled(store.isPreparingTunnel || store.connectionState == .disconnecting)
            .accessibilityLabel(action)
            .accessibilityValue(store.connectionState.title)
            .sensoryFeedback(.success, trigger: connected) { _, now in now }

            Button {
                Task { await store.pingSelectedNode() }
            } label: {
                metric(ping, symbol: "bolt.fill", pending: store.isPingingSelected)
            }
            .disabled(!canPing || store.isPingingSelected)
            .contextMenu {
                Button("Проверить все серверы", systemImage: "bolt.horizontal") {
                    Task { await store.testAllLatencies() }
                }
            }
            .accessibilityLabel("Проверить пинг")
            .accessibilityValue(ping)

            Divider().frame(height: 20)

            Button { store.toggleSpeedTest() } label: {
                metric(speed, symbol: "speedometer", pending: store.isRunningSpeedTest && store.speedTestMbps == nil)
            }
            .accessibilityLabel(store.isRunningSpeedTest ? "Остановить тест скорости" : "Проверить скорость")
            .accessibilityValue(speed)
        }
        .onChange(of: store.settings.selectedNodeID) { clearSpeed() }
        .onChange(of: store.connectionState) { clearSpeed() }
        .buttonStyle(PressScaleButtonStyle())
        .padding(8)
        .glassEffect(.regular, in: Capsule())
    }

    private var actionLabel: some View {
        HStack(spacing: 6) {
            if busy {
                ProgressView().controlSize(.small).tint(ink)
            } else {
                Image(systemName: connected ? "stop.fill" : "power")
                    .font(.footnote.weight(.semibold))
            }
            ViewThatFits(in: .horizontal) {
                Text(action).fixedSize()
                Text(action).font(.footnote.weight(.semibold)).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
        }
    }

    private func clearSpeed() {
        if store.isRunningSpeedTest { store.toggleSpeedTest() }
        store.speedTestMbps = nil
    }

    private func metric(_ title: String, symbol: String, pending: Bool) -> some View {
        Group {
            if pending {
                ProgressView().controlSize(.small)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        Image(systemName: symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(title)
                    }
                    .fixedSize()
                    Text(title).fixedSize()
                    if symbol == "speedometer", store.speedTestMbps != nil {
                        VStack(spacing: 0) {
                            Text(String(title.dropLast(" Мбит/с".count)))
                            Text("Мбит/с").font(.caption)
                        }
                    } else {
                        Image(systemName: symbol)
                    }
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .monospacedDigit()
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
        .contentShape(.rect)
    }
}
