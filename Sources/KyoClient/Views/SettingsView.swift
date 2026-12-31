// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import KyoShared
import SwiftUI

struct SettingsView: View {
    @Environment(VPNStore.self) private var store
    let iconManager: AppIconManager

    @AppStorage(SubscriptionRequest.enabledKey) private var sendHWID = true
    @AppStorage(SubscriptionRequest.randomizeKey) private var randomizeHWID = true
    @State private var showResetConfirm = false

    private var hwidFooterText: String {
        guard sendHWID else {
            return "Запросы подписок отправляются без ID, модели и версии iOS. Некоторые сервисы требуют HWID."
        }
        if randomizeHWID {
            return "Для каждой подписки создаётся свой случайный ID, модель и версия iOS. При обновлении они сохраняются."
        }
        return "Для всех подписок передаётся постоянный ID и данные этого устройства."
    }

    private var coreLocked: Bool {
        store.connectionState.isActive || store.connectionState.isBusy || store.isPreparingTunnel
    }

    private var coreBinding: Binding<VPNCoreKind> {
        Binding(
            get: { store.settings.core },
            set: { store.selectCore($0) }
        )
    }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    AboutView(iconManager: iconManager)
                } label: {
                    Label {
                        Text("О KyoClient")
                    } icon: {
                        KyoClientIconThumbnail(
                            icon: iconManager.selected,
                            image: iconManager.image(for: iconManager.selected),
                            size: 24
                        )
                    }
                }
            }

            Section {
                Picker(selection: coreBinding) {
                    ForEach(VPNCoreKind.allCases) { core in
                        Text(core.displayName).tag(core)
                    }
                } label: {
                    Label("Ядро", systemImage: "cpu")
                }
                .disabled(coreLocked)

                NavigationLink {
                    RoutingView()
                } label: {
                    LabeledContent {
                        Text(store.settings.routingMode.title)
                    } label: {
                        Label("Маршруты", systemImage: "arrow.triangle.branch")
                    }
                }
                NavigationLink {
                    LogsView()
                } label: {
                    Label("Журнал", systemImage: "doc.text")
                }
            } footer: {
                if coreLocked {
                    Text("Отключите VPN, чтобы сменить ядро.")
                } else if store.settings.core == .xray {
                    Text("Xray не поддерживает протокол TUIC.")
                }
            }

            Section {
                NavigationLink {
                    AppearanceView()
                } label: {
                    Label("Оформление", systemImage: "paintbrush")
                }
                NavigationLink {
                    AppIconPickerView(manager: iconManager)
                } label: {
                    LabeledContent {
                        Text(iconManager.selected.title)
                    } label: {
                        Label("Иконка приложения", systemImage: "app.badge")
                    }
                }
            }

            Section {
                Toggle("Передавать HWID", isOn: $sendHWID)
                if sendHWID {
                    Toggle("Случайный HWID", isOn: $randomizeHWID)
                }
            } footer: {
                Text(hwidFooterText)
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
                            Label("Обновить все", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if store.isRefreshingSubscriptions {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(store.isRefreshingSubscriptions)
                }
            }

            Section {
                Button("Сбросить профиль VPN", role: .destructive) {
                    showResetConfirm = true
                }
            } footer: {
                Text("KyoClient \(AppIdentity.modVersion)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
            }
        }
        .navigationTitle("Настройки")
        .navigationBarTitleDisplayMode(.inline)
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
            Text("Системная конфигурация KyoClient будет удалена. Добавленные серверы сохранятся.")
        }
    }
}
