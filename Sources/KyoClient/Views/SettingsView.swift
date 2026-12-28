import KyoShared
import SwiftUI

struct SettingsView: View {
    @Environment(VPNStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var showResetConfirm = false

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("О KyoClient", systemImage: "shield.lefthalf.filled")
                    }
                    Button {
                        openURL(AboutView.issuesURL)
                    } label: {
                        Label("Сообщить о проблеме", systemImage: "safari")
                    }
                    Button {
                        openURL(AboutView.githubURL)
                    } label: {
                        Label("GitHub репозиторий", systemImage: "safari")
                    }
                }

                Section {
                    NavigationLink {
                        AppearanceView()
                    } label: {
                        Label("Оформление", systemImage: "paintbrush")
                    }
                    NavigationLink {
                        LogsView()
                    } label: {
                        Label("Журнал туннеля", systemImage: "doc.text")
                    }
                    Toggle("Отладочные логи", isOn: $bindableStore.settings.debugLogs)
                        .onChange(of: store.settings.debugLogs) { _, _ in
                            Task { await store.reloadActiveConfigIfConnected() }
                        }
                }

                if !store.subscriptions.isEmpty {
                    Section("Подписки") {
                        ForEach(store.subscriptions) { sub in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sub.name)
                                    Text("\(sub.nodeCount) серв.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    Task { await store.refreshSubscription(sub) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Удалить", role: .destructive) {
                                    store.deleteSubscription(sub)
                                }
                            }
                        }

                        Button {
                            Task { await store.refreshAllSubscriptions() }
                        } label: {
                            HStack {
                                Label("Обновить все подписки", systemImage: "arrow.triangle.2.circlepath")
                                Spacer()
                                if store.isRefreshingSubscriptions {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(store.isRefreshingSubscriptions)
                    }
                }

                Section("Идентификаторы и подпись") {
                    LabeledContent("Bundle ID", value: AppIdentity.appBundleID)
                        .monospacedDigit()
                    LabeledContent("Tunnel ID", value: store.tunnelBundleID)
                        .monospacedDigit()
                    LabeledContent("Расширение") {
                        Text(store.hasBundledExtension ? "Встроено" : "Отсутствует")
                            .foregroundStyle(store.hasBundledExtension ? Appearance.semanticGreen : Appearance.semanticRed)
                    }
                    LabeledContent("App Group", value: store.activeAppGroupID ?? "AppSupport")
                        .monospacedDigit()

                    if let prov = store.provisionSummary {
                        LabeledContent("Профиль", value: prov.applicationIdentifier)
                            .monospacedDigit()
                        LabeledContent("Packet Tunnel") {
                            Text(prov.hasPacketTunnel ? "Разрешён" : "Нет")
                                .foregroundStyle(prov.hasPacketTunnel ? Appearance.semanticGreen : Appearance.semanticRed)
                        }
                        LabeledContent("Лимит памяти NE") {
                            Text(prov.hasIncreasedMemoryLimit ? "Расширенный" : "Стандартный")
                                .foregroundStyle(prov.hasIncreasedMemoryLimit ? Appearance.semanticGreen : Appearance.semanticOrange)
                        }
                        if let exp = prov.expirationDate {
                            LabeledContent("Истекает", value: exp.formatted(date: .abbreviated, time: .omitted))
                                .monospacedDigit()
                        }
                    }
                }

                Section {
                    Button("Сбросить VPN-профиль iOS", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("Настройки")
            .confirmationDialog(
                "Сбросить профиль VPN?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Сбросить", role: .destructive) {
                    Task { await store.resetVPNConfiguration() }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Системная конфигурация KyoClient будет удалена из настроек VPN iOS. Добавленные серверы сохранятся.")
            }
        }
    }
}
