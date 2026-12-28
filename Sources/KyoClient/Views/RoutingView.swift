import KyoShared
import SwiftUI

struct RoutingView: View {
    @Environment(VPNStore.self) private var store

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            Form {
                Section("Ядро") {
                    ForEach(VPNCoreKind.allCases) { core in
                        Button {
                            store.selectCore(core)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(core.displayName)
                                        .foregroundStyle(.primary)
                                    Text(core.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if store.settings.core == core && core.isImplemented {
                                    Text(core.versionLabel)
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "checkmark")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tint)
                                } else {
                                    Text("Скоро")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(!core.isImplemented)
                    }
                }

                Section {
                    Picker("Режим", selection: $bindableStore.settings.routingMode) {
                        ForEach(RoutingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("Обход локальной сети (LAN)", isOn: $bindableStore.settings.bypassLAN)
                    Toggle("Обход .ru / .рф напрямую", isOn: $bindableStore.settings.bypassLocalRU)
                    Toggle("Sniffing протоколов", isOn: $bindableStore.settings.enableSniffing)
                    Toggle("IPv6", isOn: $bindableStore.settings.enableIPv6)
                    Stepper(value: $bindableStore.settings.mtu, in: 1280...1500, step: 20) {
                        LabeledContent("MTU", value: "\(store.settings.mtu)")
                            .monospacedDigit()
                    }
                } header: {
                    Text("Маршрутизация")
                } footer: {
                    Text(store.settings.routingMode.subtitle)
                }

                Section("DNS") {
                    Picker("Сервер DNS", selection: $bindableStore.settings.dnsPreset) {
                        ForEach(DNSPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }

                    if store.settings.dnsPreset == .custom {
                        TextField("1.1.1.1 или https://dns.example/dns-query", text: $bindableStore.settings.customDNSServer)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit {
                                Task { await store.reloadActiveConfigIfConnected() }
                            }
                    } else {
                        LabeledContent("Адрес", value: store.settings.dnsPreset.displayAddress)
                            .font(.subheadline)
                            .monospacedDigit()
                    }
                }

                Section("Сессия") {
                    LabeledContent("Статус", value: store.connectionState.title)
                    LabeledContent("Время", value: store.currentUptimeText)
                        .monospacedDigit()
                    LabeledContent("Загрузка", value: "\(ByteFormat.rate(store.stats.downlinkRate))  (\(ByteFormat.bytes(store.stats.downlinkTotal)))")
                        .monospacedDigit()
                    LabeledContent("Отдача", value: "\(ByteFormat.rate(store.stats.uplinkRate))  (\(ByteFormat.bytes(store.stats.uplinkTotal)))")
                        .monospacedDigit()
                    if store.stats.memoryBytes > 0 {
                        LabeledContent("Память ядра", value: ByteFormat.bytes(store.stats.memoryBytes))
                            .monospacedDigit()
                    }
                }
            }
            .navigationTitle("Маршруты")
            .onChange(of: store.settings) { oldValue, newValue in
                store.persist()
                if oldValue.customDNSServer == newValue.customDNSServer {
                    Task { await store.reloadActiveConfigIfConnected() }
                }
            }
        }
    }
}
