import KyoShared
import SwiftUI

struct SettingsView: View {
    @Environment(VPNStore.self) private var store
    @Environment(\.openURL) private var openURL
    let iconManager: AppIconManager

    @State private var showResetConfirm = false

    var body: some View {
        NavigationStack {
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
                    Button {
                        openURL(AboutView.issuesURL)
                    } label: {
                        Label("Сообщить о проблеме", systemImage: "safari")
                    }
                    Button {
                        openURL(AboutView.githubURL)
                    } label: {
                        Label("GitHub", systemImage: "safari")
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
                    NavigationLink {
                        LogsView()
                    } label: {
                        Label("Журнал", systemImage: "doc.text")
                    }
                    Button("Сбросить профиль VPN", role: .destructive) {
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
                Text("Системная конфигурация KyoClient будет удалена. Добавленные серверы сохранятся.")
            }
        }
    }
}
