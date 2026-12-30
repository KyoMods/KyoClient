// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import KyoShared
import SwiftUI

struct RoutingView: View {
    @Environment(VPNStore.self) private var store
    @AppStorage(Appearance.tintKey) private var tintHex = Appearance.defaultTintHex

    var body: some View {
        @Bindable var bindableStore = store

        Form {
            Section("Трафик") {
                ForEach(RoutingMode.allCases) { mode in
                    Button {
                        bindableStore.settings.routingMode = mode
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mode.title)
                                Text(description(for: mode))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.settings.routingMode == mode {
                                Image(systemName: "checkmark").foregroundStyle(Appearance.color(hex: tintHex))
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.settings.routingMode == mode ? .isSelected : [])
                }
            }

            if store.settings.routingMode != .direct {
                Section("Без VPN") {
                    if store.settings.routingMode == .rule {
                        Toggle("Сайты .ru, .рф и .su", isOn: $bindableStore.settings.bypassLocalRU)
                    } else {
                        Toggle("Локальная сеть", isOn: $bindableStore.settings.bypassLAN)
                    }
                }
            }

            Section {
                Picker("DNS", selection: $bindableStore.settings.dnsPreset) {
                    ForEach(DNSPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }

                if store.settings.dnsPreset == .custom {
                    TextField("1.1.1.1", text: $bindableStore.settings.customDNSServer)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            Task { await store.reloadActiveConfigIfConnected() }
                        }
                }
                NavigationLink("Дополнительно") {
                    AdvancedRoutingView()
                }
            }
        }
        .navigationTitle("Маршруты")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.settings) { oldValue, newValue in
            store.persist()
            if oldValue.customDNSServer == newValue.customDNSServer {
                Task { await store.reloadActiveConfigIfConnected() }
            }
        }
    }
    private func description(for mode: RoutingMode) -> String {
        switch mode {
        case .rule: "Локальная сеть работает напрямую. Для сайтов можно задать исключения"
        case .global: "Интернет через выбранный сервер"
        case .direct: "Туннель остаётся включённым, трафик идёт в обход сервера"
        }
    }
}

private struct AdvancedRoutingView: View {
    @Environment(VPNStore.self) private var store

    var body: some View {
        @Bindable var bindableStore = store

        Form {
            Section("Параметры сети") {
                LabeledContent("Ядро", value: store.settings.core.displayName)
                Toggle("Определение доменов", isOn: $bindableStore.settings.enableSniffing)
                Toggle("IPv6", isOn: $bindableStore.settings.enableIPv6)
                Stepper(value: $bindableStore.settings.mtu, in: 1280...1500, step: 20) {
                    LabeledContent("MTU", value: "\(store.settings.mtu)")
                        .monospacedDigit()
                }
            }

            Section("Текущая сессия") {
                LabeledContent("Статус", value: store.connectionState.title)
                LabeledContent("Время", value: store.currentUptimeText)
                    .monospacedDigit()
                LabeledContent("Загрузка", value: "\(ByteFormat.rate(store.stats.downlinkRate)) (\(ByteFormat.bytes(store.stats.downlinkTotal)))")
                    .monospacedDigit()
                LabeledContent("Отдача", value: "\(ByteFormat.rate(store.stats.uplinkRate)) (\(ByteFormat.bytes(store.stats.uplinkTotal)))")
                    .monospacedDigit()
                if store.stats.memoryBytes > 0 {
                    LabeledContent("Память", value: ByteFormat.bytes(store.stats.memoryBytes))
                        .monospacedDigit()
                }
            }
        }
        .navigationTitle("Дополнительно")
        .navigationBarTitleDisplayMode(.inline)
    }
}
