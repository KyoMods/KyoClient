// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import KyoShared
import SwiftUI

struct LogsView: View {
    @Environment(VPNStore.self) private var store
    @AppStorage(Appearance.tintKey) private var tintHex = Appearance.defaultTintHex
    @State private var search = ""

    private var filteredLogs: [TunnelLogEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.logs.reversed() }
        return store.logs.reversed().filter {
            $0.message.localizedCaseInsensitiveContains(query)
                || $0.level.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        Group {
            if store.logs.isEmpty {
                ContentUnavailableView(
                    "Логов пока нет",
                    systemImage: "doc.text",
                    description: Text("Подключите туннель и нажмите обновить.")
                )
            } else {
                List(filteredLogs) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(entry.level.uppercased())
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(color(for: entry.level))
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.message)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                .listStyle(.plain)
                .searchable(text: $search, prompt: "Фильтр")
            }
        }
        .navigationTitle("Журнал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Обновить", systemImage: "arrow.clockwise") {
                    Task { await store.refreshLogs() }
                }
                Button("Очистить", systemImage: "trash", role: .destructive) {
                    Task { await store.clearLogs() }
                }
                .disabled(store.logs.isEmpty)
            }
        }
        .task {
            await store.refreshLogs()
        }
    }

    private func color(for level: String) -> Color {
        switch level.lowercased() {
        case "error": return Appearance.semanticRed
        case "warn": return Appearance.semanticOrange
        case "info": return Appearance.color(hex: tintHex)
        default: return .secondary
        }
    }
}
